package com.aidenlive.castle.data.discovery

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import com.aidenlive.castle.core.discovery.SubnetSweep
import com.aidenlive.castle.core.receiver.Endpoint
import com.aidenlive.castle.core.receiver.Identity
import com.aidenlive.castle.core.receiver.Protocol
import com.aidenlive.castle.core.receiver.ReceiverKind
import com.aidenlive.castle.core.receiver.Sighting
import com.aidenlive.castle.data.network.LocalNetwork
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import java.net.Inet4Address
import java.util.concurrent.Executors
import kotlin.coroutines.resume

/** One discovery method on the local network. Collected while discovery runs; cancelled to stop. */
fun interface DiscoverySource {
    fun events(lan: LocalNetwork): Flow<DiscoveryEvent>
}

/**
 * The unicast sweep of the /24 on 47630 (CRP) and 8060 (ECP), 32 probes at a time with a
 * 600 ms timeout (crp-v1.md #2). Runs once per scan; finds receivers when multicast is blocked.
 */
class SweepSource(private val prober: EndpointProber) : DiscoverySource {
    override fun events(lan: LocalNetwork): Flow<DiscoveryEvent> = channelFlow {
        val gate = Semaphore(SubnetSweep.CONCURRENCY)
        coroutineScope {
            for (t in SubnetSweep.targets(lan.address)) {
                launch(Dispatchers.IO) {
                    gate.withPermit {
                        val s = when (t.port) {
                            SubnetSweep.PORT_CRP -> prober.probeCrp(t.host, t.port, SubnetSweep.TIMEOUT_MS)
                            else -> prober.probeRoku(t.host, SubnetSweep.TIMEOUT_MS)
                        }
                        s?.let { send(DiscoveryEvent.Seen(it)) }
                    }
                }
            }
        }
    }
}

/**
 * mDNS: `_castle._tcp` (optional for receivers, crp-v1.md #2) and `_airplay._tcp`, which on
 * Android is listed only so the user sees why an Apple TV can't be used (ADR 0004).
 */
class NsdSource(context: Context, private val prober: EndpointProber) : DiscoverySource {
    private val nsd = context.applicationContext.getSystemService(NsdManager::class.java)

    /** Pre-34 NsdManager allows one resolve at a time. */
    private val resolveLock = Mutex()

    override fun events(lan: LocalNetwork): Flow<DiscoveryEvent> = callbackFlow {
        val listeners = mutableListOf<NsdManager.DiscoveryListener>()
        val names = java.util.concurrent.ConcurrentHashMap<String, Identity>()

        fun browse(type: String) {
            val l = object : NsdManager.DiscoveryListener {
                override fun onServiceFound(info: NsdServiceInfo) {
                    launch {
                        val resolved = resolveLock.withLock { resolve(info) } ?: return@launch
                        val host = hostOf(resolved) ?: return@launch
                        if (type == CASTLE) {
                            prober.probeCrp(host, resolved.port, ttlMs = TTL)?.let { s ->
                                s.identities.firstOrNull { it.type == Identity.Type.CRP_ID }?.let { names[info.serviceName] = it }
                                trySend(DiscoveryEvent.Seen(s))
                            }
                        } else {
                            val model = resolved.attributes["model"]?.let { String(it) }
                            val id = Identity.host(host)
                            names[info.serviceName] = id
                            trySend(
                                DiscoveryEvent.Seen(
                                    Sighting(
                                        Endpoint(Protocol.AIRPLAY, "$host:${resolved.port}"), setOf(id), info.serviceName, model,
                                        if (model?.startsWith("AppleTV") == true) ReceiverKind.APPLE_TV else ReceiverKind.TV,
                                        System.currentTimeMillis(), TTL,
                                    ),
                                ),
                            )
                        }
                    }
                }

                override fun onServiceLost(info: NsdServiceInfo) {
                    // AirPlay "lost" only removes the AirPlay row identity if nothing else claims it; the
                    // registry's TTL handles the rest. Castle receivers are removed by their CRP id.
                    names.remove(info.serviceName)?.takeIf { it.type == Identity.Type.CRP_ID }?.let { trySend(DiscoveryEvent.Gone(it)) }
                }

                override fun onDiscoveryStarted(serviceType: String) = Unit
                override fun onDiscoveryStopped(serviceType: String) = Unit
                override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) = Unit
                override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) = Unit
            }
            try {
                nsd.discoverServices(type, NsdManager.PROTOCOL_DNS_SD, l)
                listeners += l
            } catch (_: IllegalArgumentException) {
            }
        }

        browse(CASTLE)
        browse(AIRPLAY)
        awaitClose {
            for (l in listeners) runCatching { nsd.stopServiceDiscovery(l) }
        }
    }

    private suspend fun resolve(info: NsdServiceInfo): NsdServiceInfo? = suspendCancellableCoroutine { cont ->
        if (Build.VERSION.SDK_INT >= 34) {
            val executor = Executors.newSingleThreadExecutor()
            val cb = object : NsdManager.ServiceInfoCallback {
                override fun onServiceInfoCallbackRegistrationFailed(errorCode: Int) {
                    if (cont.isActive) cont.resume(null)
                    executor.shutdown()
                }

                override fun onServiceUpdated(serviceInfo: NsdServiceInfo) {
                    if (cont.isActive) cont.resume(serviceInfo)
                    runCatching { nsd.unregisterServiceInfoCallback(this) }
                }

                override fun onServiceLost() = Unit
                override fun onServiceInfoCallbackUnregistered() {
                    executor.shutdown()
                }
            }
            nsd.registerServiceInfoCallback(info, executor, cb)
            cont.invokeOnCancellation { runCatching { nsd.unregisterServiceInfoCallback(cb) } }
        } else {
            @Suppress("DEPRECATION")
            nsd.resolveService(
                info,
                object : NsdManager.ResolveListener {
                    override fun onResolveFailed(serviceInfo: NsdServiceInfo, errorCode: Int) {
                        if (cont.isActive) cont.resume(null)
                    }

                    override fun onServiceResolved(serviceInfo: NsdServiceInfo) {
                        if (cont.isActive) cont.resume(serviceInfo)
                    }
                },
            )
        }
    }

    private fun hostOf(info: NsdServiceInfo): String? =
        if (Build.VERSION.SDK_INT >= 34) {
            info.hostAddresses.firstOrNull { it is Inet4Address }?.hostAddress ?: info.hostAddresses.firstOrNull()?.hostAddress
        } else {
            @Suppress("DEPRECATION")
            info.host?.hostAddress
        }

    private companion object {
        const val CASTLE = "_castle._tcp"
        const val AIRPLAY = "_airplay._tcp"
        const val TTL = 30 * 60_000L
    }
}
