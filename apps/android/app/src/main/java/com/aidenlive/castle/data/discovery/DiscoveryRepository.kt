package com.aidenlive.castle.data.discovery

import com.aidenlive.castle.core.crp.CrpClient
import com.aidenlive.castle.core.receiver.Endpoint
import com.aidenlive.castle.core.receiver.Protocol
import com.aidenlive.castle.core.receiver.Receiver
import com.aidenlive.castle.core.receiver.ReceiverRegistry
import com.aidenlive.castle.core.receiver.Sighting
import com.aidenlive.castle.data.network.NetworkMonitor
import com.aidenlive.castle.data.network.NetworkStatus
import com.aidenlive.castle.data.pairing.PairingStore
import com.aidenlive.castle.data.permission.LocalNetworkAccess
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull

data class ScanState(
    val scanning: Boolean = false,
    /** True once one full 8 s active window has passed since the last (re)start. */
    val windowElapsed: Boolean = false,
    /** Whether LAN methods (SSDP, mDNS, sweep) ran in this scan; false when permission is missing. */
    val lanMethodsRan: Boolean = false,
)

sealed interface AddResult {
    data class Added(val receiver: Receiver) : AddResult
    data object InvalidAddress : AddResult
    data class NothingThere(val host: String) : AddResult
}

/**
 * Discovery module (architecture.md, ADR 0007): runs every method in parallel for 8 s,
 * then keeps listening passively while started, and merges results with [ReceiverRegistry].
 */
class DiscoveryRepository(
    private val scope: CoroutineScope,
    private val network: NetworkMonitor,
    private val localNetworkAccess: LocalNetworkAccess,
    private val pairingStore: PairingStore,
    private val castSource: CastRouteSource,
    private val lanSources: List<DiscoverySource>,
    private val prober: EndpointProber,
) {
    private val registry = ReceiverRegistry(ANDROID_PROTOCOLS)
    private val mutex = Mutex()
    private val raw = MutableStateFlow<List<Receiver>>(emptyList())
    private val _scan = MutableStateFlow(ScanState())
    val scan: StateFlow<ScanState> = _scan.asStateFlow()

    private var job: Job? = null
    private var watchers = 0

    /** Merged receivers with CRP pairing applied. */
    val receivers: StateFlow<List<Receiver>> = combine(raw, pairingStore.paired) { _, paired ->
        val ids = paired.map { it.receiverId }.toSet()
        mutex.withLock { registry.receivers(ids) }
    }.stateIn(scope, SharingStarted.Eagerly, emptyList())

    fun readiness(r: Receiver) = registry.readiness(r)

    /** A screen that shows receivers is visible. Discovery runs while at least one is. */
    fun acquire() {
        watchers++
        if (job == null) restart()
    }

    fun release() {
        watchers = (watchers - 1).coerceAtLeast(0)
        if (watchers == 0) {
            job?.cancel()
            job = null
            _scan.update { it.copy(scanning = false) }
        }
    }

    /** Pull to refresh: re-run every method; existing rows stay until they expire. */
    fun refresh() = restart()

    private fun restart() {
        job?.cancel()
        job = scope.launch {
            val lanAllowed = localNetworkAccess.refresh().let { localNetworkAccess.allowsLan }
            _scan.value = ScanState(scanning = true, windowElapsed = false, lanMethodsRan = false)
            launch { castSource.events().collect { handle(it) } }
            launch {
                network.status.collectLatest { st ->
                    if (st is NetworkStatus.Connected && lanAllowed) {
                        _scan.update { it.copy(lanMethodsRan = true) }
                        kotlinx.coroutines.coroutineScope {
                            for (src in lanSources) launch { src.events(st.lan).collect { handle(it) } }
                            launch { probePaired() }
                        }
                    }
                }
            }
            launch {
                delay(ACTIVE_WINDOW_MS)
                _scan.update { it.copy(scanning = false, windowElapsed = true) }
            }
            launch {
                while (isActive) {
                    delay(PRUNE_EVERY_MS)
                    if (mutex.withLock { registry.prune(System.currentTimeMillis()) }) publish()
                }
            }
        }
    }

    /** Receivers paired before are tried at their last address straight away. */
    private suspend fun probePaired() {
        for (p in pairingStore.paired.first()) {
            prober.probeCrp(p.host, p.port)?.let { handle(DiscoveryEvent.Seen(it)) }
        }
    }

    private suspend fun handle(e: DiscoveryEvent) {
        val changed = mutex.withLock {
            when (e) {
                is DiscoveryEvent.Seen -> registry.report(e.sighting)
                is DiscoveryEvent.Gone -> registry.removeIdentity(e.identity)
            }
        }
        if (e is DiscoveryEvent.Seen) rememberAddress(e.sighting)
        if (changed) publish()
    }

    private suspend fun rememberAddress(s: Sighting) {
        if (s.endpoint.protocol != Protocol.CRP) return
        val id = s.endpoint.details[ReceiverRegistry.DETAIL_CRP_ID] ?: return
        val host = s.endpoint.host ?: return
        val port = s.endpoint.port ?: return
        pairingStore.updateAddress(id, host, port)
    }

    private suspend fun publish() {
        raw.value = mutex.withLock { registry.receivers() }
    }

    /** "Add by address": tries CRP, then Roku ECP. Accepts `host` or `host:port`. */
    suspend fun addByAddress(input: String): AddResult {
        val text = input.trim()
        val m = ADDRESS.matchEntire(text) ?: return AddResult.InvalidAddress
        val host = m.groupValues[1]
        val port = m.groupValues[2].takeIf { it.isNotEmpty() }?.toIntOrNull() ?: CrpClient.DEFAULT_PORT
        if (port !in 1..65535) return AddResult.InvalidAddress
        val found = listOfNotNull(
            prober.probeCrp(host, port, timeoutMs = 3_000, ttlMs = MANUAL_TTL),
            prober.probeRoku(host, timeoutMs = 3_000, ttlMs = MANUAL_TTL),
        )
        if (found.isEmpty()) return AddResult.NothingThere(host)
        found.forEach { handle(DiscoveryEvent.Seen(it)) }
        val r = withTimeoutOrNull(2_000) {
            receivers.map { list -> list.firstOrNull { rx -> rx.endpoints.any { it.host == host } } }.first { it != null }
        } ?: return AddResult.NothingThere(host)
        return AddResult.Added(r)
    }

    /** The latest copy of a receiver by id, for the session and pairing flows. */
    fun find(id: String): Receiver? = receivers.value.firstOrNull { it.id == id }

    fun findByCrpId(crpId: String): Receiver? = receivers.value.firstOrNull { r ->
        r.endpoints.any { it.protocol == Protocol.CRP && it.details[ReceiverRegistry.DETAIL_CRP_ID] == crpId }
    }

    /** Reports a CRP endpoint learned outside discovery (QR pairing, channel launch). */
    suspend fun reportCrp(host: String, port: Int): Receiver? {
        val s = prober.probeCrp(host, port, timeoutMs = 3_000, ttlMs = MANUAL_TTL) ?: return null
        handle(DiscoveryEvent.Seen(s))
        val crpId = s.endpoint.details[ReceiverRegistry.DETAIL_CRP_ID] ?: return null
        return withTimeoutOrNull(2_000) { receivers.map { findByCrpId(crpId) }.first { it != null } }
    }

    companion object {
        /** AirPlay is listed (so the row explains itself) but never chosen on Android (ADR 0004). */
        val ANDROID_PROTOCOLS = setOf(Protocol.CRP, Protocol.CAST, Protocol.DLNA, Protocol.ECP)
        const val ACTIVE_WINDOW_MS = 8_000L
        private const val PRUNE_EVERY_MS = 15_000L
        private const val MANUAL_TTL = 24 * 60 * 60_000L
        private val ADDRESS = Regex("^((?:\\d{1,3}\\.){3}\\d{1,3}|[A-Za-z0-9-]+(?:\\.[A-Za-z0-9-]+)*)(?::(\\d{1,5}))?$")

        fun endpointFor(r: Receiver): Endpoint? = r.bestEndpoint(ANDROID_PROTOCOLS)
    }
}
