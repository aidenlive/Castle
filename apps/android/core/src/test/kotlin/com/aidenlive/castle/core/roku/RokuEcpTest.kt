package com.aidenlive.castle.core.roku

import com.aidenlive.castle.core.net.HttpRequest
import com.aidenlive.castle.core.net.HttpResponse
import com.aidenlive.castle.core.xml.XmlException
import org.junit.Test
import java.io.IOException
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertIs
import kotlin.test.assertTrue

class RokuEcpTest {
    private val deviceInfo = """<?xml version="1.0" encoding="UTF-8" ?>
<device-info>
	<udn>29380045-0806-1041-80d7-d83134b5ee3e</udn>
	<serial-number>YJ00AB123456</serial-number>
	<device-id>S0A4123456789</device-id>
	<vendor-name>TCL</vendor-name>
	<model-name>TCL•Roku TV</model-name>
	<model-number>7105X</model-number>
	<model-region>US</model-region>
	<is-tv>true</is-tv>
	<is-stick>false</is-stick>
	<supports-ethernet>true</supports-ethernet>
	<wifi-mac>d8:31:34:b5:ee:3e</wifi-mac>
	<network-type>wifi</network-type>
	<friendly-device-name>TCL•Roku TV - YJ00AB123456</friendly-device-name>
	<friendly-model-name>TCL•Roku TV</friendly-model-name>
	<default-device-name>TCL•Roku TV - YJ00AB123456</default-device-name>
	<user-device-name>Living Room TV</user-device-name>
	<software-version>14.5.4</software-version>
	<software-build>4204</software-build>
	<power-mode>PowerOn</power-mode>
	<developer-enabled>false</developer-enabled>
</device-info>
"""

    @Test
    fun parsesDeviceInfo() {
        val d = RokuDeviceInfo.parse(deviceInfo)
        assertEquals("YJ00AB123456", d.serialNumber)
        assertEquals("Living Room TV", d.displayName)
        assertEquals("7105X", d.modelNumber)
        assertTrue(d.isTv)
        assertEquals("14.5.4", d.softwareVersion)
    }

    @Test
    fun displayNameFallsBack() {
        val d = RokuDeviceInfo.parse("<device-info><serial-number>X</serial-number><vendor-name>Roku</vendor-name><model-name>Express</model-name></device-info>")
        assertEquals("Roku Express", d.displayName)
    }

    @Test
    fun refusesDoctypeAndMalformedXml() {
        assertFailsWith<XmlException> {
            RokuDeviceInfo.parse("<?xml version=\"1.0\"?><!DOCTYPE x [<!ENTITY e SYSTEM \"file:///etc/passwd\">]><device-info><serial-number>&e;</serial-number></device-info>")
        }
        assertFailsWith<XmlException> { RokuDeviceInfo.parse("<device-info><serial-number>X</device-info>") }
        assertFailsWith<XmlException> { RokuDeviceInfo.parse("<root/>") }
    }

    @Test
    fun parsesApps() {
        val apps = RokuApps.parse("""<?xml version="1.0" encoding="UTF-8" ?><apps><app id="31012" type="menu" version="2.0.0">FandangoNOW</app><app id="dev" type="appl" version="0.1.0">Castle</app></apps>""")
        assertEquals(listOf("31012", "dev"), apps.map { it.id })
        assertEquals("Castle", apps[1].name)
    }

    @Test
    fun classifiesLaunchResponses() {
        assertEquals(LaunchResult.Launched, RokuEcp.classifyLaunch(200, ""))
        assertEquals(LaunchResult.Launched, RokuEcp.classifyLaunch(204, ""))
        assertEquals(LaunchResult.LimitedMode, RokuEcp.classifyLaunch(403, "ECP command not allowed in Limited mode."))
        assertEquals(LaunchResult.LimitedMode, RokuEcp.classifyLaunch(200, "ECP command not allowed in Limited mode."))
        assertEquals(LaunchResult.LimitedMode, RokuEcp.classifyLaunch(403, ""))
        assertEquals(LaunchResult.NotInstalled, RokuEcp.classifyLaunch(404, ""))
        assertIs<LaunchResult.Refused>(RokuEcp.classifyLaunch(503, "busy"))
    }

    @Test
    fun launchPostsTheDeepLink() {
        val seen = mutableListOf<HttpRequest>()
        val ecp = RokuEcp { r -> seen += r; HttpResponse(200, emptyMap(), ByteArray(0), r.url) }
        assertEquals(LaunchResult.Launched, ecp.launch("192.168.1.40", "dev"))
        assertEquals("POST", seen.single().method)
        assertEquals("http://192.168.1.40:8060/launch/dev?contentId=castle.receiver&mediaType=shortFormVideo", seen.single().url)
        val down = RokuEcp { throw IOException("No route to host") }
        assertIs<LaunchResult.Unreachable>(down.launch("192.168.1.40", "dev"))
    }
}
