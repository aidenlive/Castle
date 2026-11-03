package com.aidenlive.castle.core.ssdp

import org.junit.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class SsdpTest {
    @Test
    fun buildsAMulticastSearch() {
        val m = Ssdp.mSearch(Ssdp.ST_CRP)
        assertEquals(
            "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 2\r\n" +
                "ST: urn:castle-cast:service:receiver:1\r\nUSER-AGENT: Android UPnP/1.1 Castle/0.1.0\r\n\r\n",
            m,
        )
    }

    @Test
    fun unicastSearchOmitsMx() {
        val m = Ssdp.mSearch(Ssdp.ST_ROKU_ECP, host = "192.168.1.40:1900")
        assertTrue(m.contains("HOST: 192.168.1.40:1900\r\n"))
        assertFalse(m.contains("MX:"))
    }

    @Test
    fun parsesACastleReceiverResponse() {
        val text = "HTTP/1.1 200 OK\r\nCACHE-CONTROL: max-age=1800\r\nST: urn:castle-cast:service:receiver:1\r\n" +
            "USN: uuid:rk-YJ00AB123456::urn:castle-cast:service:receiver:1\r\nLOCATION: http://192.168.1.40:47630/crp/v1/info\r\n" +
            "SERVER: Roku/14.5 UPnP/1.1 Castle/0.1.0\r\nX-CRP-NAME: Living Room\r\n\r\n"
        val m = Ssdp.parse(text)!!
        assertEquals(SsdpMessage.Kind.RESPONSE, m.kind)
        assertEquals(SsdpMessage.Classification.CRP, m.classification)
        assertEquals("rk-YJ00AB123456", m.uuid)
        assertEquals("192.168.1.40", m.locationHost)
        assertEquals("Living Room", m.crpName)
        assertEquals(1800, m.maxAgeSeconds)
    }

    @Test
    fun parsesARokuEcpResponseWithMixedCaseHeaders() {
        val text = "HTTP/1.1 200 OK\r\nCache-Control: max-age=3600\r\nST: roku:ecp\r\nUSN: uuid:roku:ecp:YJ00AB123456\r\nExt: \r\n" +
            "Server: Roku/14.5.4 UPnP/1.0 Roku/14.5.4\r\nLOCATION: http://192.168.1.40:8060/\r\ndevice-group.roku.com: 1F2E3D4C5B6A7980\r\n\r\n"
        val m = Ssdp.parse(text)!!
        assertEquals(SsdpMessage.Classification.ROKU_ECP, m.classification)
        assertEquals("YJ00AB123456", m.rokuSerial)
        assertEquals("http://192.168.1.40:8060/", m.location)
        assertEquals(3600, m.maxAgeSeconds)
        assertEquals("", m.header("ext"))
    }

    @Test
    fun parsesDlnaNotifyAliveAndByeBye() {
        val alive = "NOTIFY * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nCACHE-CONTROL: max-age=1800\r\n" +
            "LOCATION: http://192.168.1.52:9197/dmr\r\nNT: urn:schemas-upnp-org:device:MediaRenderer:1\r\nNTS: ssdp:alive\r\n" +
            "SERVER: SHP, UPnP/1.0, Samsung UPnP SDK/1.0\r\nUSN: uuid:0c3cd7c4-0091-1000-8e54-a0d0dc6e0b4b::urn:schemas-upnp-org:device:MediaRenderer:1\r\n\r\n"
        val m = Ssdp.parse(alive)!!
        assertEquals(SsdpMessage.Kind.NOTIFY, m.kind)
        assertEquals(SsdpMessage.Classification.DLNA_RENDERER, m.classification)
        assertEquals("0c3cd7c4-0091-1000-8e54-a0d0dc6e0b4b", m.uuid)
        assertFalse(m.isByeBye)
        val bye = Ssdp.parse(alive.replace("ssdp:alive", "ssdp:byebye"))!!
        assertTrue(bye.isByeBye)
    }

    @Test
    fun ignoresNonSuccessAndGarbage() {
        assertNull(Ssdp.parse("HTTP/1.1 404 Not Found\r\n\r\n"))
        assertNull(Ssdp.parse("hello"))
        assertNull(Ssdp.parse(""))
        assertEquals(SsdpMessage.Kind.SEARCH, Ssdp.parse(Ssdp.mSearch("ssdp:all"))!!.kind)
    }

    @Test
    fun acceptsBareLineFeeds() {
        val m = Ssdp.parse("HTTP/1.1 200 OK\nST: roku:ecp\nUSN: uuid:roku:ecp:X1\nLOCATION: http://10.0.0.3:8060/\n\n")!!
        assertEquals("X1", m.rokuSerial)
    }
}
