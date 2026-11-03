package com.aidenlive.castle.data.discovery

import android.content.Context
import android.net.wifi.WifiManager
import com.aidenlive.castle.core.receiver.Identity
import com.aidenlive.castle.core.ssdp.Ssdp
import com.aidenlive.castle.core.ssdp.SsdpMessage
import com.aidenlive.castle.data.network.LocalNetwork
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.channels.ProducerScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import java.io.IOException
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.MulticastSocket
import java.net.NetworkInterface
import java.net.SocketTimeoutException
import java.net.URI
import java.util.concurrent.ConcurrentHashMap

/**
 * SSDP for Castle receivers, Roku (ECP) and DLNA renderers (ADR 0007). Sends M-SEARCH three
 * times, listens for unicast replies, and listens passively for NOTIFY on 1900 while the
 * flow is collected. Holds a [WifiManager.MulticastLock] for the duration.
 */
class SsdpSource(context: Context, private val prober: EndpointProber) : DiscoverySource {
    private val app = context.applicationContext
    private val wifi = app.getSystemService(WifiManager::class.java)

    /** Location → time last probed, so a burst of NOTIFYs causes one probe. */
    private val recentlyProbed = ConcurrentHashMap<String, Long>()

    override fun events(lan: LocalNetwork): Flow<DiscoveryEvent> = channelFlow {
        val lock = wifi?.createMulticastLock("castle-ssdp")?.apply { setReferenceCounted(false); acquire() }
        val search = DatagramSocket(null).apply {
            reuseAddress = true
            bind(InetSocketAddress(lan.address, 0))
            soTimeout = 500
        }
        val notify: MulticastSocket? = try {
            MulticastSocket(null).apply {
                reuseAddress = true
                bind(InetSocketAddress(Ssdp.PORT))
                soTimeout = 1_000
                val nif = NetworkInterface.getByInetAddress(lan.address)
                joinGroup(InetSocketAddress(InetAddress.getByName(Ssdp.MULTICAST_ADDRESS), Ssdp.PORT), nif)
            }
        } catch (_: IOException) {
            null // Another app holds 1900 or the join failed: searches still work.
        }
        try {
            launch(Dispatchers.IO) {
                val group = InetAddress.getByName(Ssdp.MULTICAST_ADDRESS)
                repeat(3) {
                    for (st in Ssdp.CASTLE_TARGETS) {
                        val bytes = Ssdp.mSearch(st).toByteArray(Charsets.US_ASCII)
                        try {
                            search.send(DatagramPacket(bytes, bytes.size, group, Ssdp.PORT))
                        } catch (_: IOException) {
                        }
                    }
                    delay(1_000)
                }
            }
            launch(Dispatchers.IO) { receiveLoop(search) }
            if (notify != null) launch(Dispatchers.IO) { receiveLoop(notify) }
            awaitCancellation()
        } finally {
            search.close()
            notify?.close()
            lock?.release()
        }
    }

    private suspend fun ProducerScope<DiscoveryEvent>.receiveLoop(socket: DatagramSocket) {
        val buf = ByteArray(4096)
        while (isActive && !socket.isClosed) {
            val packet = DatagramPacket(buf, buf.size)
            try {
                socket.receive(packet)
            } catch (_: SocketTimeoutException) {
                continue
            } catch (_: IOException) {
                break
            }
            val text = String(packet.data, packet.offset, packet.length, Charsets.UTF_8)
            val msg = Ssdp.parse(text) ?: continue
            if (msg.kind == SsdpMessage.Kind.SEARCH) continue
            launch { handle(msg) }
        }
    }

    private suspend fun ProducerScope<DiscoveryEvent>.handle(msg: SsdpMessage) {
        val cls = msg.classification
        if (cls == SsdpMessage.Classification.OTHER) return
        if (msg.isByeBye) {
            val id = when (cls) {
                SsdpMessage.Classification.CRP -> msg.uuid?.let { Identity.crpId(it) }
                SsdpMessage.Classification.ROKU_ECP -> msg.rokuSerial?.let { Identity.rokuSerial(it) }
                SsdpMessage.Classification.DLNA_RENDERER -> msg.uuid?.let { Identity.udn(it) }
                SsdpMessage.Classification.OTHER -> null
            }
            id?.let { send(DiscoveryEvent.Gone(it)) }
            return
        }
        val location = msg.location ?: return
        val now = System.currentTimeMillis()
        val last = recentlyProbed[location]
        if (last != null && now - last < REPROBE_MS) return
        recentlyProbed[location] = now
        val ttl = msg.maxAgeSeconds * 1000L
        val uri = runCatching { URI(location) }.getOrNull() ?: return
        val host = uri.host ?: return
        when (cls) {
            SsdpMessage.Classification.CRP -> {
                val port = if (uri.port > 0) uri.port else 47630
                prober.probeCrp(host, port, ttlMs = ttl)?.let { send(DiscoveryEvent.Seen(it)) }
            }
            SsdpMessage.Classification.ROKU_ECP -> {
                prober.probeRoku(host, ttlMs = ttl)?.let { send(DiscoveryEvent.Seen(it)) }
                // The Castle channel may be running without answering multicast (feasibility R4).
                prober.probeCrp(host, ttlMs = ttl)?.let { send(DiscoveryEvent.Seen(it)) }
            }
            SsdpMessage.Classification.DLNA_RENDERER -> prober.probeDlna(location, ttlMs = ttl)?.let { send(DiscoveryEvent.Seen(it)) }
            SsdpMessage.Classification.OTHER -> Unit
        }
    }

    private companion object {
        const val REPROBE_MS = 60_000L
    }
}
