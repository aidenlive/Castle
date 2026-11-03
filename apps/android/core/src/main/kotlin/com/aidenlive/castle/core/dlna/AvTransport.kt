package com.aidenlive.castle.core.dlna

import com.aidenlive.castle.core.crp.Capabilities
import com.aidenlive.castle.core.crp.Container
import com.aidenlive.castle.core.crp.Format
import com.aidenlive.castle.core.crp.Kind
import com.aidenlive.castle.core.crp.MediaItem
import com.aidenlive.castle.core.crp.PlaybackState
import com.aidenlive.castle.core.media.MimeTypes
import com.aidenlive.castle.core.xml.SafeXml
import com.aidenlive.castle.core.xml.XmlException
import com.aidenlive.castle.core.xml.childText
import com.aidenlive.castle.core.xml.descendants
import com.aidenlive.castle.core.xml.localNameOrName
import org.w3c.dom.Element

/** A SOAP action ready to POST to a service's control URL. */
data class SoapRequest(val controlUrl: String, val soapAction: String, val body: String) {
    val headers: Map<String, String>
        get() = mapOf("Content-Type" to "text/xml; charset=\"utf-8\"", "SOAPACTION" to soapAction)
}

class UpnpFault(val errorCode: Int?, val description: String?) : Exception("UPnP error ${errorCode ?: "?"}: ${description ?: ""}")

object Soap {
    fun envelope(serviceType: String, action: String, args: List<Pair<String, String>>): String = buildString {
        append("<?xml version=\"1.0\" encoding=\"utf-8\"?>")
        append("<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\">")
        append("<s:Body><u:").append(action).append(" xmlns:u=\"").append(SafeXml.escape(serviceType)).append("\">")
        for ((k, v) in args) append('<').append(k).append('>').append(SafeXml.escape(v)).append("</").append(k).append('>')
        append("</u:").append(action).append("></s:Body></s:Envelope>")
    }

    fun request(service: UpnpService, action: String, args: List<Pair<String, String>>) =
        SoapRequest(service.controlUrl, "\"${service.serviceType}#$action\"", envelope(service.serviceType, action, args))

    /**
     * Reads `<u:{action}Response>` into a map of argument name → text.
     * Throws [UpnpFault] for a SOAP fault, [XmlException] for anything unreadable.
     */
    fun parseResponse(action: String, xml: String): Map<String, String> {
        val root = SafeXml.parse(xml).documentElement
        root.descendants("UPnPError").firstOrNull()?.let { e ->
            throw UpnpFault(e.childText("errorCode")?.toIntOrNull(), e.childText("errorDescription"))
        }
        if (root.descendants("Fault").isNotEmpty()) throw UpnpFault(null, root.descendants("faultstring").firstOrNull()?.textContent?.trim())
        val resp = root.descendants("${action}Response").firstOrNull() ?: throw XmlException("No ${action}Response in reply")
        val out = LinkedHashMap<String, String>()
        val nodes = resp.childNodes
        for (i in 0 until nodes.length) {
            val n = nodes.item(i)
            if (n is Element) out[n.localNameOrName()] = n.textContent ?: ""
        }
        return out
    }
}

/** UPnP `H+:MM:SS[.F+]` times. */
object UpnpTime {
    fun format(ms: Long): String {
        val total = (ms.coerceAtLeast(0) / 1000)
        return String.format(java.util.Locale.ROOT, "%02d:%02d:%02d", total / 3600, (total / 60) % 60, total % 60)
    }

    /** Null for `NOT_IMPLEMENTED`, empty, or malformed values. */
    fun parse(s: String?): Long? {
        val t = s?.trim() ?: return null
        val m = Regex("^\\+?(\\d+):(\\d{1,2}):(\\d{1,2})(?:\\.(\\d+)(?:/(\\d+))?)?$").matchEntire(t) ?: return null
        val (h, mi, se) = Triple(m.groupValues[1].toLong(), m.groupValues[2].toLong(), m.groupValues[3].toLong())
        if (mi > 59 || se > 59) return null
        val frac = m.groupValues[4]
        val denom = m.groupValues[5]
        val fracMs = when {
            frac.isEmpty() -> 0L
            denom.isNotEmpty() -> (frac.toLong() * 1000 / denom.toLong().coerceAtLeast(1))
            else -> (("0.$frac").toDouble() * 1000).toLong()
        }
        return ((h * 3600 + mi * 60 + se) * 1000) + fracMs
    }
}

data class TransportInfo(val state: String, val status: String?) {
    /** Maps `CurrentTransportState` onto CRP states. */
    val playbackState: PlaybackState
        get() = when (state.uppercase()) {
            "PLAYING" -> PlaybackState.PLAYING
            "PAUSED_PLAYBACK", "PAUSED_RECORDING" -> PlaybackState.PAUSED
            "TRANSITIONING" -> PlaybackState.BUFFERING
            "STOPPED" -> PlaybackState.IDLE
            "NO_MEDIA_PRESENT" -> PlaybackState.IDLE
            else -> PlaybackState.IDLE
        }

    val isError: Boolean get() = status != null && !status.equals("OK", ignoreCase = true)
}

data class PositionInfo(val track: Int?, val durationMs: Long?, val relTimeMs: Long?, val trackUri: String?)

/** Builders and parsers for AVTransport:1, RenderingControl:1 and ConnectionManager:1. */
object AvTransport {
    fun setUri(service: UpnpService, uri: String, metadata: String) = Soap.request(
        service, "SetAVTransportURI", listOf("InstanceID" to "0", "CurrentURI" to uri, "CurrentURIMetaData" to metadata),
    )

    fun play(service: UpnpService) = Soap.request(service, "Play", listOf("InstanceID" to "0", "Speed" to "1"))
    fun pause(service: UpnpService) = Soap.request(service, "Pause", listOf("InstanceID" to "0"))
    fun stop(service: UpnpService) = Soap.request(service, "Stop", listOf("InstanceID" to "0"))

    fun seek(service: UpnpService, positionMs: Long) =
        Soap.request(service, "Seek", listOf("InstanceID" to "0", "Unit" to "REL_TIME", "Target" to UpnpTime.format(positionMs)))

    fun getPositionInfo(service: UpnpService) = Soap.request(service, "GetPositionInfo", listOf("InstanceID" to "0"))
    fun getTransportInfo(service: UpnpService) = Soap.request(service, "GetTransportInfo", listOf("InstanceID" to "0"))

    /** [level] 0–1 is scaled to the usual 0–100 range of `DesiredVolume`. */
    fun setVolume(renderingControl: UpnpService, level: Double) = Soap.request(
        renderingControl, "SetVolume",
        listOf("InstanceID" to "0", "Channel" to "Master", "DesiredVolume" to (level.coerceIn(0.0, 1.0) * 100).toInt().toString()),
    )

    fun getProtocolInfo(connectionManager: UpnpService) = Soap.request(connectionManager, "GetProtocolInfo", emptyList())

    fun parseTransportInfo(xml: String): TransportInfo {
        val m = Soap.parseResponse("GetTransportInfo", xml)
        return TransportInfo(m["CurrentTransportState"]?.trim() ?: "STOPPED", m["CurrentTransportStatus"]?.trim())
    }

    fun parsePositionInfo(xml: String): PositionInfo {
        val m = Soap.parseResponse("GetPositionInfo", xml)
        return PositionInfo(
            track = m["Track"]?.trim()?.toIntOrNull(),
            durationMs = UpnpTime.parse(m["TrackDuration"])?.takeIf { it > 0 },
            relTimeMs = UpnpTime.parse(m["RelTime"]),
            trackUri = m["TrackURI"]?.trim()?.takeIf { it.isNotEmpty() },
        )
    }

    /** DIDL-Lite metadata for one item. Returned unescaped; [Soap.envelope] escapes it as an argument. */
    fun didl(item: MediaItem, quirks: DlnaQuirks = DlnaQuirks.DEFAULT): String {
        val mime = MimeTypes.forItem(item)
        val upnpClass = when (item.kind) {
            Kind.VIDEO -> "object.item.videoItem"
            Kind.AUDIO -> "object.item.audioItem.musicTrack"
            Kind.IMAGE -> "object.item.imageItem.photo"
        }
        val features = if (quirks.wildcardProtocolInfo || item.kind == Kind.IMAGE) "*" else DLNA_STREAMING_FEATURES
        val duration = item.durationMs?.let { " duration=\"${UpnpTime.format(it)}.000\"" } ?: ""
        val e = SafeXml::escape
        return buildString {
            append("<DIDL-Lite xmlns=\"urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" ")
            append("xmlns:upnp=\"urn:schemas-upnp-org:metadata-1-0/upnp/\">")
            append("<item id=\"").append(e(item.id)).append("\" parentID=\"0\" restricted=\"1\">")
            append("<dc:title>").append(e(item.title)).append("</dc:title>")
            item.subtitle?.let { append("<upnp:artist>").append(e(it)).append("</upnp:artist>") }
            append("<upnp:class>").append(upnpClass).append("</upnp:class>")
            item.artworkUrl?.let { append("<upnp:albumArtURI>").append(e(it)).append("</upnp:albumArtURI>") }
            append("<res protocolInfo=\"http-get:*:").append(e(mime)).append(':').append(features).append('"').append(duration).append('>')
            append(e(item.url)).append("</res></item></DIDL-Lite>")
        }
    }

    /** DLNA flags: byte-range seek supported, streaming transfer mode, DLNA 1.5. */
    const val DLNA_STREAMING_FEATURES = "DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000"
}

/** One entry of a ConnectionManager `Sink` list: `http-get:*:video/mp4:DLNA.ORG_PN=…`. */
data class ProtocolInfo(val protocol: String, val network: String, val contentFormat: String, val additional: String) {
    companion object {
        fun parseList(list: String): List<ProtocolInfo> = list.split(',').mapNotNull { raw ->
            val parts = raw.trim().split(':', limit = 4)
            if (parts.size < 3) null else ProtocolInfo(parts[0], parts[1], parts[2].lowercase(), parts.getOrElse(3) { "*" })
        }

        /**
         * What a renderer says it can accept, in CRP terms. Progressive only unless the sink
         * lists an HLS or DASH MIME type. DLNA has no native queue (the app keeps one).
         */
        fun capabilities(sink: List<ProtocolInfo>, hasVolume: Boolean): Capabilities {
            val http = sink.filter { it.protocol.equals("http-get", ignoreCase = true) }
            val mimes = http.map { it.contentFormat }.toSet()
            val wildcard = "*" in mimes || "*/*" in mimes
            val kinds = linkedSetOf<Kind>()
            val containers = linkedSetOf<Container>()
            val formats = linkedSetOf(Format.PROGRESSIVE)
            for (m in mimes) {
                when {
                    m.startsWith("video/") -> kinds += Kind.VIDEO
                    m.startsWith("audio/") -> kinds += Kind.AUDIO
                    m.startsWith("image/") -> kinds += Kind.IMAGE
                }
                if (m in MimeTypes.HLS) { formats += Format.HLS; kinds += Kind.VIDEO }
                if (m == MimeTypes.DASH) { formats += Format.DASH; kinds += Kind.VIDEO }
                MimeTypes.containerFor(m)?.let { containers += it }
            }
            if (wildcard) {
                kinds += Kind.entries
                containers += Container.entries
            }
            return Capabilities(
                kinds = kinds.toList(), formats = formats.toList(), containers = containers.toList(),
                queue = false, seek = true, volume = hasVolume, requestHeaders = false,
            )
        }
    }
}

/**
 * Per-model renderer workarounds, keyed by manufacturer and model. Entries are added only
 * after a model is tested on hardware (docs/guides/android.md); the table starts empty so
 * nothing here is guessed.
 */
data class DlnaQuirks(
    val wildcardProtocolInfo: Boolean = false,
    val seekUnsupported: Boolean = false,
    val stopBeforeSetUri: Boolean = false,
) {
    companion object {
        val DEFAULT = DlnaQuirks()
        private val table: List<Triple<Regex, Regex, DlnaQuirks>> = emptyList()

        fun lookup(manufacturer: String?, model: String?): DlnaQuirks =
            table.firstOrNull { (mf, md, _) -> mf.containsMatchIn(manufacturer ?: "") && md.containsMatchIn(model ?: "") }?.third ?: DEFAULT
    }
}
