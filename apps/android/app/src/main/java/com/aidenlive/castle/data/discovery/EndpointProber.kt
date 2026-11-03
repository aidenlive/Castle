package com.aidenlive.castle.data.discovery

import com.aidenlive.castle.core.crp.CrpClient
import com.aidenlive.castle.core.crp.CrpException
import com.aidenlive.castle.core.crp.Platform
import com.aidenlive.castle.core.dlna.DlnaDevice
import com.aidenlive.castle.core.net.HttpRequest
import com.aidenlive.castle.core.net.UrlConnectionTransport
import com.aidenlive.castle.core.receiver.Endpoint
import com.aidenlive.castle.core.receiver.Identity
import com.aidenlive.castle.core.receiver.PairingState
import com.aidenlive.castle.core.receiver.Protocol
import com.aidenlive.castle.core.receiver.ReceiverKind
import com.aidenlive.castle.core.receiver.ReceiverRegistry
import com.aidenlive.castle.core.receiver.Sighting
import com.aidenlive.castle.core.roku.RokuEcp
import com.aidenlive.castle.core.xml.XmlException
import com.aidenlive.castle.BuildConfig
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.IOException
import java.net.URI

/** What discovery methods report to the repository. */
sealed interface DiscoveryEvent {
    data class Seen(val sighting: Sighting) : DiscoveryEvent
    data class Gone(val identity: Identity) : DiscoveryEvent
}

/**
 * Turns an address into a [Sighting] by asking the device who it is: CRP `info`, Roku
 * `query/device-info`, or the UPnP description. Each probe is one short HTTP request.
 */
class EndpointProber(private val clock: () -> Long = System::currentTimeMillis) {
    private val ecp = RokuEcp()

    suspend fun probeCrp(host: String, port: Int = CrpClient.DEFAULT_PORT, timeoutMs: Int = 1_500, ttlMs: Long = TTL_PROBED): Sighting? =
        withContext(Dispatchers.IO) {
            try {
                val info = CrpClient(host, port).info(timeoutMs)
                Sighting(
                    endpoint = Endpoint(
                        protocol = Protocol.CRP,
                        address = "$host:$port",
                        capabilities = info.capabilities,
                        pairing = if (info.pairing.required) PairingState.REQUIRED else PairingState.NONE,
                        details = mapOf(ReceiverRegistry.DETAIL_CRP_ID to info.receiver.id),
                    ),
                    identities = setOf(Identity.crpId(info.receiver.id), Identity.host(host)),
                    name = info.receiver.name,
                    model = info.receiver.model,
                    kind = if (info.receiver.platform == Platform.ROKU) ReceiverKind.ROKU else ReceiverKind.OTHER,
                    seenAtMs = clock(),
                    ttlMs = ttlMs,
                )
            } catch (_: CrpException) {
                null
            }
        }

    suspend fun probeRoku(host: String, timeoutMs: Int = 1_500, ttlMs: Long = TTL_PROBED): Sighting? = withContext(Dispatchers.IO) {
        try {
            val d = ecp.queryDeviceInfo(host, timeoutMs = timeoutMs)
            val apps = ecp.queryApps(host)
            val installed = apps?.any { it.id == BuildConfig.CASTLE_ROKU_CHANNEL_ID }
            Sighting(
                endpoint = Endpoint(
                    protocol = Protocol.ECP,
                    address = "$host:${RokuEcp.PORT}",
                    details = buildMap { installed?.let { put(Endpoint.DETAIL_CASTLE_INSTALLED, it.toString()) } },
                ),
                identities = setOf(Identity.rokuSerial(d.serialNumber), Identity.host(host)),
                name = d.displayName,
                model = d.modelName,
                kind = ReceiverKind.ROKU,
                seenAtMs = clock(),
                ttlMs = ttlMs,
            )
        } catch (_: IOException) {
            null
        } catch (_: XmlException) {
            null
        }
    }

    suspend fun probeDlna(location: String, ttlMs: Long = TTL_PROBED): Sighting? = withContext(Dispatchers.IO) {
        try {
            val uri = URI(location)
            val host = uri.host ?: return@withContext null
            if (uri.scheme != "http") return@withContext null
            val res = UrlConnectionTransport.execute(HttpRequest("GET", location, connectTimeoutMs = 2_000, readTimeoutMs = 3_000, maxResponseBytes = 256 * 1024))
            if (res.status != 200) return@withContext null
            val d = DlnaDevice.parse(res.text, location)
            if (d.avTransport == null) return@withContext null
            val port = if (uri.port > 0) uri.port else 80
            Sighting(
                endpoint = Endpoint(
                    protocol = Protocol.DLNA,
                    address = "$host:$port",
                    details = buildMap {
                        put(Endpoint.DETAIL_LOCATION, location)
                        d.manufacturer?.let { put(Endpoint.DETAIL_MANUFACTURER, it) }
                    },
                ),
                identities = setOf(Identity.udn(d.udn), Identity.host(host)),
                name = d.friendlyName,
                model = d.modelName,
                kind = ReceiverKind.TV,
                seenAtMs = clock(),
                ttlMs = ttlMs,
            )
        } catch (_: IOException) {
            null
        } catch (_: XmlException) {
            null
        } catch (_: IllegalArgumentException) {
            null
        }
    }

    companion object {
        /** A probed device stays listed for 30 minutes without being seen again. */
        const val TTL_PROBED = 30 * 60_000L
    }
}
