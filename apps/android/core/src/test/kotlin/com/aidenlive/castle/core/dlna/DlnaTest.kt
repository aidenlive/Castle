package com.aidenlive.castle.core.dlna

import com.aidenlive.castle.core.crp.Container
import com.aidenlive.castle.core.crp.Format
import com.aidenlive.castle.core.crp.Kind
import com.aidenlive.castle.core.crp.MediaItem
import com.aidenlive.castle.core.crp.PlaybackState
import com.aidenlive.castle.core.net.HttpRequest
import com.aidenlive.castle.core.net.HttpResponse
import com.aidenlive.castle.core.xml.SafeXml
import org.junit.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class DlnaTest {
    private val samsung = """<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0" xmlns:dlna="urn:schemas-dlna-org:device-1-0" xmlns:sec="http://www.sec.co.kr/dlna">
  <specVersion><major>1</major><minor>0</minor></specVersion>
  <device>
    <deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>
    <dlna:X_DLNADOC>DMR-1.50</dlna:X_DLNADOC>
    <friendlyName>[TV] Samsung Q60 Series (55)</friendlyName>
    <manufacturer>Samsung Electronics</manufacturer>
    <manufacturerURL>http://www.samsung.com/sec</manufacturerURL>
    <modelName>QN55Q60RAFXZA</modelName>
    <modelNumber>AllShare1.0</modelNumber>
    <UDN>uuid:0c3cd7c4-0091-1000-8e54-a0d0dc6e0b4b</UDN>
    <sec:deviceID>P0DQCJAN</sec:deviceID>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:RenderingControl:1</serviceType>
        <serviceId>urn:upnp-org:serviceId:RenderingControl</serviceId>
        <controlURL>/upnp/control/RenderingControl1</controlURL>
        <eventSubURL>/upnp/event/RenderingControl1</eventSubURL>
        <SCPDURL>/RenderingControl_1.xml</SCPDURL>
      </service>
      <service>
        <serviceType>urn:schemas-upnp-org:service:ConnectionManager:1</serviceType>
        <serviceId>urn:upnp-org:serviceId:ConnectionManager</serviceId>
        <controlURL>/upnp/control/ConnectionManager1</controlURL>
        <eventSubURL>/upnp/event/ConnectionManager1</eventSubURL>
        <SCPDURL>/ConnectionManager_1.xml</SCPDURL>
      </service>
      <service>
        <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
        <serviceId>urn:upnp-org:serviceId:AVTransport</serviceId>
        <controlURL>/upnp/control/AVTransport1</controlURL>
        <eventSubURL>/upnp/event/AVTransport1</eventSubURL>
        <SCPDURL>/AVTransport_1.xml</SCPDURL>
      </service>
    </serviceList>
  </device>
</root>"""

    /** A renderer nested in a root device, with URLBase and relative URLs without a leading slash. */
    private val nested = """<?xml version="1.0" encoding="utf-8"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <URLBase>http://192.168.1.60:49152</URLBase>
  <device>
    <deviceType>urn:schemas-upnp-org:device:Basic:1</deviceType>
    <friendlyName>Living room AVR</friendlyName>
    <UDN>uuid:root-1</UDN>
    <deviceList>
      <device>
        <deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>
        <friendlyName>AVR Renderer</friendlyName>
        <manufacturer>Denon</manufacturer>
        <modelName>AVR-X1600H</modelName>
        <UDN>uuid:renderer-1</UDN>
        <serviceList>
          <service>
            <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
            <serviceId>urn:upnp-org:serviceId:AVTransport</serviceId>
            <controlURL>upnp/control/avt</controlURL>
          </service>
        </serviceList>
      </device>
    </deviceList>
  </device>
</root>"""

    @Test
    fun parsesASamsungDescription() {
        val d = DlnaDevice.parse(samsung, "http://192.168.1.52:9197/dmr")
        assertEquals("uuid:0c3cd7c4-0091-1000-8e54-a0d0dc6e0b4b", d.udn)
        assertEquals("[TV] Samsung Q60 Series (55)", d.friendlyName)
        assertEquals("Samsung Electronics", d.manufacturer)
        assertEquals("http://192.168.1.52:9197/upnp/control/AVTransport1", d.avTransport?.controlUrl)
        assertEquals("http://192.168.1.52:9197/upnp/control/RenderingControl1", d.renderingControl?.controlUrl)
        assertEquals("192.168.1.52", d.host)
    }

    @Test
    fun findsANestedRendererAndHonoursUrlBase() {
        val d = DlnaDevice.parse(nested, "http://192.168.1.60:49152/description.xml")
        assertEquals("uuid:renderer-1", d.udn)
        assertEquals("AVR Renderer", d.friendlyName)
        assertEquals("http://192.168.1.60:49152/upnp/control/avt", d.avTransport?.controlUrl)
        assertNull(d.renderingControl)
    }

    @Test
    fun buildsSoapActions() {
        val d = DlnaDevice.parse(samsung, "http://192.168.1.52:9197/dmr")
        val play = AvTransport.play(d.avTransport!!)
        assertEquals("\"urn:schemas-upnp-org:service:AVTransport:1#Play\"", play.soapAction)
        assertEquals("http://192.168.1.52:9197/upnp/control/AVTransport1", play.controlUrl)
        assertTrue(play.body.contains("<u:Play xmlns:u=\"urn:schemas-upnp-org:service:AVTransport:1\"><InstanceID>0</InstanceID><Speed>1</Speed></u:Play>"))
        SafeXml.parse(play.body) // well-formed

        val seek = AvTransport.seek(d.avTransport!!, 3_723_000)
        assertTrue(seek.body.contains("<Unit>REL_TIME</Unit><Target>01:02:03</Target>"))

        val vol = AvTransport.setVolume(d.renderingControl!!, 0.35)
        assertTrue(vol.body.contains("<Channel>Master</Channel><DesiredVolume>35</DesiredVolume>"))
    }

    @Test
    fun setUriEscapesDidlInsideSoap() {
        val d = DlnaDevice.parse(samsung, "http://192.168.1.52:9197/dmr")
        val item = MediaItem("a1", "http://192.168.1.20:47631/m/0123456789abcdef0123456789abcdef/clip.mp4?x=1&y=2", Kind.VIDEO, Format.PROGRESSIVE, Container.MP4, title = "Tom & Jerry <1>", durationMs = 65_000)
        val didl = AvTransport.didl(item)
        assertTrue(didl.contains("<dc:title>Tom &amp; Jerry &lt;1&gt;</dc:title>"))
        assertTrue(didl.contains("protocolInfo=\"http-get:*:video/mp4:${AvTransport.DLNA_STREAMING_FEATURES}\""))
        assertTrue(didl.contains("duration=\"00:01:05.000\""))
        assertTrue(didl.contains("<upnp:class>object.item.videoItem</upnp:class>"))
        SafeXml.parse(didl)

        val req = AvTransport.setUri(d.avTransport!!, item.url, didl)
        val doc = SafeXml.parse(req.body)
        val args = Soap.parseResponse("SetAVTransportURI", req.body.replace("u:SetAVTransportURI", "u:SetAVTransportURIResponse"))
        assertEquals(item.url, args["CurrentURI"])
        assertEquals(didl, args["CurrentURIMetaData"])
        assertTrue(doc.documentElement.localName == "Envelope")
    }

    @Test
    fun imagesUseWildcardProtocolInfo() {
        val item = MediaItem("p", "http://h/p.jpg", Kind.IMAGE, Format.PROGRESSIVE, Container.JPEG, title = "P")
        val didl = AvTransport.didl(item)
        assertTrue(didl.contains("http-get:*:image/jpeg:*"))
        assertTrue(didl.contains("object.item.imageItem.photo"))
    }

    @Test
    fun parsesTransportAndPositionInfo() {
        val t = AvTransport.parseTransportInfo(
            """<?xml version="1.0" encoding="utf-8"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:GetTransportInfoResponse xmlns:u="urn:schemas-upnp-org:service:AVTransport:1"><CurrentTransportState>PAUSED_PLAYBACK</CurrentTransportState><CurrentTransportStatus>OK</CurrentTransportStatus><CurrentSpeed>1</CurrentSpeed></u:GetTransportInfoResponse></s:Body></s:Envelope>""",
        )
        assertEquals(PlaybackState.PAUSED, t.playbackState)
        assertFalse(t.isError)

        val p = AvTransport.parsePositionInfo(
            """<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body><u:GetPositionInfoResponse xmlns:u="urn:schemas-upnp-org:service:AVTransport:1"><Track>1</Track><TrackDuration>0:22:05.000</TrackDuration><TrackMetaData>NOT_IMPLEMENTED</TrackMetaData><TrackURI>http://192.168.1.20:47631/m/aa/clip.mp4</TrackURI><RelTime>0:01:01.500</RelTime><AbsTime>NOT_IMPLEMENTED</AbsTime><RelCount>2147483647</RelCount><AbsCount>2147483647</AbsCount></u:GetPositionInfoResponse></s:Body></s:Envelope>""",
        )
        assertEquals(1_325_000, p.durationMs)
        assertEquals(61_500, p.relTimeMs)
        assertEquals("http://192.168.1.20:47631/m/aa/clip.mp4", p.trackUri)
    }

    @Test
    fun parsesSoapFaults() {
        val fault = """<?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body><s:Fault><faultcode>s:Client</faultcode><faultstring>UPnPError</faultstring><detail><UPnPError xmlns="urn:schemas-upnp-org:control-1-0"><errorCode>701</errorCode><errorDescription>Transition not available</errorDescription></UPnPError></detail></s:Fault></s:Body></s:Envelope>"""
        val e = assertFailsWith<UpnpFault> { AvTransport.parseTransportInfo(fault) }
        assertEquals(701, e.errorCode)
        assertEquals("Transition not available", e.description)
    }

    @Test
    fun parsesUpnpTimes() {
        assertEquals(0, UpnpTime.parse("0:00:00"))
        assertEquals(3_723_250, UpnpTime.parse("01:02:03.25"))
        assertEquals(1_500, UpnpTime.parse("0:00:01.1/2"))
        assertNull(UpnpTime.parse("NOT_IMPLEMENTED"))
        assertNull(UpnpTime.parse(""))
        assertNull(UpnpTime.parse("0:61:00"))
        assertEquals("00:00:00", UpnpTime.format(-5))
        assertEquals("10:00:01", UpnpTime.format(36_001_999))
    }

    @Test
    fun protocolInfoBecomesCapabilities() {
        val sink = ProtocolInfo.parseList(
            "http-get:*:video/mp4:DLNA.ORG_PN=AVC_MP4_BL_CIF15_AAC_520;DLNA.ORG_OP=01,http-get:*:video/x-matroska:*," +
                "http-get:*:audio/mpeg:DLNA.ORG_PN=MP3,http-get:*:image/jpeg:DLNA.ORG_PN=JPEG_LRG,rtsp-rtp-udp:*:video/h264:*," +
                "http-get:*:application/vnd.apple.mpegurl:*",
        )
        assertEquals(6, sink.size)
        val caps = ProtocolInfo.capabilities(sink, hasVolume = true)
        assertEquals(setOf(Kind.VIDEO, Kind.AUDIO, Kind.IMAGE), caps.kinds.toSet())
        assertEquals(setOf(Format.PROGRESSIVE, Format.HLS), caps.formats.toSet())
        assertEquals(setOf(Container.MP4, Container.MKV, Container.MP3, Container.JPEG), caps.containers.toSet())
        assertFalse(caps.queue)
        assertTrue(caps.volume)
        assertEquals(false, caps.requestHeaders)
    }

    @Test
    fun clientPostsSoapAndPolls() {
        val d = DlnaDevice.parse(samsung, "http://192.168.1.52:9197/dmr")
        val sent = mutableListOf<HttpRequest>()
        val client = DlnaClient(d) { r ->
            sent += r
            val action = r.headers["SOAPACTION"]!!.substringAfter('#').trimEnd('"')
            val body = when (action) {
                "GetTransportInfo" -> "<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\"><s:Body><u:GetTransportInfoResponse xmlns:u=\"urn:schemas-upnp-org:service:AVTransport:1\"><CurrentTransportState>PLAYING</CurrentTransportState><CurrentTransportStatus>OK</CurrentTransportStatus></u:GetTransportInfoResponse></s:Body></s:Envelope>"
                else -> "<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\"><s:Body><u:${action}Response xmlns:u=\"x\"/></s:Body></s:Envelope>"
            }
            HttpResponse(200, emptyMap(), body.toByteArray(), r.url)
        }
        client.load(MediaItem("a", "http://h/a.mp4", Kind.VIDEO, Format.PROGRESSIVE, Container.MP4, title = "A"))
        client.play()
        assertEquals(PlaybackState.PLAYING, client.transportInfo().playbackState)
        assertEquals(listOf("SetAVTransportURI", "Play", "GetTransportInfo"), sent.map { it.headers["SOAPACTION"]!!.substringAfter('#').trimEnd('"') })
        assertEquals("text/xml; charset=\"utf-8\"", sent[0].headers["Content-Type"])
    }

    @Test
    fun clientMapsHttp500FaultsToUpnpFault() {
        val d = DlnaDevice.parse(samsung, "http://192.168.1.52:9197/dmr")
        val client = DlnaClient(d) { r ->
            HttpResponse(500, emptyMap(), "<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\"><s:Body><s:Fault><detail><UPnPError><errorCode>710</errorCode><errorDescription>Seek mode not supported</errorDescription></UPnPError></detail></s:Fault></s:Body></s:Envelope>".toByteArray(), r.url)
        }
        val e = assertFailsWith<UpnpFault> { client.seek(1000) }
        assertEquals(710, e.errorCode)
    }
}
