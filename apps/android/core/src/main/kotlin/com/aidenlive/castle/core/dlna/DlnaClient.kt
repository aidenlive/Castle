package com.aidenlive.castle.core.dlna

import com.aidenlive.castle.core.crp.Capabilities
import com.aidenlive.castle.core.crp.MediaItem
import com.aidenlive.castle.core.net.HttpRequest
import com.aidenlive.castle.core.net.HttpTransport
import com.aidenlive.castle.core.net.UrlConnectionTransport
import com.aidenlive.castle.core.xml.XmlException
import java.io.IOException

/** Blocking UPnP AV control for one renderer. The app polls status; DLNA has no push here. */
class DlnaClient(val device: DlnaDevice, private val transport: HttpTransport = UrlConnectionTransport) {
    val quirks: DlnaQuirks = DlnaQuirks.lookup(device.manufacturer, device.modelName)
    private val av: UpnpService = device.avTransport ?: throw IllegalArgumentException("Device has no AVTransport service")

    fun load(item: MediaItem) {
        if (quirks.stopBeforeSetUri) runCatching { stop() }
        call(AvTransport.setUri(av, item.url, AvTransport.didl(item, quirks)), "SetAVTransportURI")
    }

    fun play() { call(AvTransport.play(av), "Play") }
    fun pause() { call(AvTransport.pause(av), "Pause") }
    fun stop() { call(AvTransport.stop(av), "Stop") }

    fun seek(positionMs: Long) {
        if (quirks.seekUnsupported) throw UpnpFault(710, "Seek is not supported on this model")
        call(AvTransport.seek(av, positionMs), "Seek")
    }

    fun transportInfo(): TransportInfo = AvTransport.parseTransportInfo(call(AvTransport.getTransportInfo(av), "GetTransportInfo"))
    fun positionInfo(): PositionInfo = AvTransport.parsePositionInfo(call(AvTransport.getPositionInfo(av), "GetPositionInfo"))

    val supportsVolume: Boolean get() = device.renderingControl != null

    fun setVolume(level: Double) {
        val rc = device.renderingControl ?: throw UpnpFault(401, "This TV has no volume control over the network")
        call(AvTransport.setVolume(rc, level), "SetVolume")
    }

    /** From ConnectionManager `GetProtocolInfo`; a permissive progressive-only set when the TV does not answer. */
    fun capabilities(): Capabilities {
        val cm = device.connectionManager
        if (cm != null) {
            try {
                val m = Soap.parseResponse("GetProtocolInfo", call(AvTransport.getProtocolInfo(cm), "GetProtocolInfo"))
                val sink = ProtocolInfo.parseList(m["Sink"] ?: "")
                if (sink.isNotEmpty()) return ProtocolInfo.capabilities(sink, supportsVolume)
            } catch (_: IOException) {
            } catch (_: XmlException) {
            } catch (_: UpnpFault) {
            }
        }
        return ProtocolInfo.capabilities(ProtocolInfo.parseList(FALLBACK_SINK), supportsVolume)
    }

    private fun call(req: SoapRequest, action: String): String {
        val res = transport.execute(
            HttpRequest("POST", req.controlUrl, req.headers, req.body.toByteArray(Charsets.UTF_8), connectTimeoutMs = 3_000, readTimeoutMs = 6_000),
        )
        val text = res.text
        if (res.status == 500 && text.contains("UPnPError")) {
            Soap.parseResponse(action, text) // throws UpnpFault
        }
        if (res.status !in 200..299) throw IOException("$action answered HTTP ${res.status}")
        return text
    }

    companion object {
        /** Used when a renderer does not answer GetProtocolInfo: the common baseline formats only. */
        const val FALLBACK_SINK = "http-get:*:video/mp4:*,http-get:*:audio/mpeg:*,http-get:*:audio/mp4:*,http-get:*:image/jpeg:*,http-get:*:image/png:*"
    }
}
