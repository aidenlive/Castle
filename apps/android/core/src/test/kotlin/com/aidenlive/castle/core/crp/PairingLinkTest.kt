package com.aidenlive.castle.core.crp

import org.junit.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class PairingLinkTest {
    @Test
    fun parsesAPercentEncodedLink() {
        val link = PairingLink.parse("castle://pair?r=rk-YJ00AB123456&h=192.168.1.40&p=47630&c=7K3M9QX2TA&n=Living%20Room%20%E2%80%94%20TV")
        assertEquals(PairingLink("rk-YJ00AB123456", "192.168.1.40", 47630, "7K3M9QX2TA", "Living Room — TV"), link)
    }

    @Test
    fun plusIsALiteralPlus() {
        assertEquals("A+B", PairingLink.parse("castle://pair?r=x&h=10.0.0.2&p=1&c=7K3M9QX2TA&n=A+B")?.name)
    }

    @Test
    fun roundTripsThroughToUri() {
        val link = PairingLink("sim-ab12", "10.0.0.9", 47630, "0123456789", "Den & Kitchen")
        assertEquals("castle://pair?r=sim-ab12&h=10.0.0.9&p=47630&c=0123456789&n=Den%20%26%20Kitchen", link.toUri())
        assertEquals(link, PairingLink.parse(link.toUri()))
    }

    @Test
    fun rejectsMalformedLinks() {
        val bad = listOf(
            "https://pair?r=x&h=h&p=1&c=7K3M9QX2TA",
            "castle://pair",
            "castle://pair?h=h&p=1&c=7K3M9QX2TA",
            "castle://pair?r=x&h=h&p=0&c=7K3M9QX2TA",
            "castle://pair?r=x&h=h&p=1&c=7K3M9QX2TU",
            "castle://pair?r=x&h=h%2Fevil&p=1&c=7K3M9QX2TA",
            "castle://pair?r=x&h=h&p=1&c=7K3M9QX2TA&n=%E2%80",
            "castle://pair?r=x&h=h&p=1&c=7K3M9QX2TA&n=%zz",
            "castle://pair?r=a%20b&h=h&p=1&c=7K3M9QX2TA",
        )
        for (b in bad) assertNull(PairingLink.parse(b), b)
    }
}
