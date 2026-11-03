package com.aidenlive.castle.core.receiver

import com.aidenlive.castle.core.crp.Capabilities

/** Protocols in preference order (architecture.md): crp › cast › airplay › dlna › ecp. */
enum class Protocol(val preference: Int) { CRP(0), CAST(1), AIRPLAY(2), DLNA(3), ECP(4) }

enum class ReceiverKind { ROKU, CHROMECAST, APPLE_TV, TV, OTHER }

enum class PairingState { NONE, REQUIRED, PAIRED }

/** How to reach one receiver with one protocol. */
data class Endpoint(
    val protocol: Protocol,
    /** `host:port` for network protocols, or the SDK route id for Cast. */
    val address: String,
    val capabilities: Capabilities? = null,
    val pairing: PairingState = PairingState.NONE,
    /** Protocol-specific details an adapter needs, e.g. the DLNA description URL. */
    val details: Map<String, String> = emptyMap(),
) {
    val host: String? get() = if (protocol == Protocol.CAST) details[DETAIL_HOST] else address.substringBeforeLast(':').removePrefix("[").removeSuffix("]")
    val port: Int? get() = if (protocol == Protocol.CAST) null else address.substringAfterLast(':').toIntOrNull()

    companion object {
        const val DETAIL_HOST = "host"
        const val DETAIL_LOCATION = "location"
        const val DETAIL_MANUFACTURER = "manufacturer"
        const val DETAIL_CASTLE_INSTALLED = "castleInstalled"
    }
}

/** One physical device. */
data class Receiver(
    /** Stable: Roku serial · Cast device ID · UPnP UDN · CRP receiver id (architecture.md). */
    val id: String,
    val name: String,
    val model: String?,
    val kind: ReceiverKind,
    val endpoints: List<Endpoint>,
) {
    /** Best endpoint among the protocols this sender can use; null when none is usable. */
    fun bestEndpoint(supported: Set<Protocol>): Endpoint? =
        endpoints.filter { it.protocol in supported }.minByOrNull { it.protocol.preference }

    fun endpoint(protocol: Protocol): Endpoint? = endpoints.firstOrNull { it.protocol == protocol }
}

/** What the home screen groups by (spec F1). */
enum class Readiness {
    /** Paired, or no pairing needed. */
    READY,

    /** Needs pairing first. */
    NEEDS_PAIRING,

    /** A Roku reachable only by ECP: the Castle channel is not running or not installed. */
    NEEDS_CHANNEL,

    /** Found, but only through a protocol this platform cannot use (AirPlay on Android). */
    UNSUPPORTED,
}

fun Receiver.readiness(supported: Set<Protocol>): Readiness {
    val best = bestEndpoint(supported) ?: return Readiness.UNSUPPORTED
    return when {
        best.protocol == Protocol.ECP -> Readiness.NEEDS_CHANNEL
        best.pairing == PairingState.REQUIRED -> Readiness.NEEDS_PAIRING
        else -> Readiness.READY
    }
}
