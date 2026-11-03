package com.aidenlive.castle.core.crp

import com.aidenlive.castle.core.Fixtures
import com.aidenlive.castle.core.json.JsonString
import org.junit.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

class SigningTest {
    private val secret = (Fixtures.signing["secret"] as JsonString).value
    private val secretHex = (Fixtures.signing["secretHex"] as JsonString).value

    @Test
    fun secretDecodesToTheVectorBytes() {
        assertEquals(secretHex, CrpSigning.hex(CrpSigning.decodeSecret(secret)))
        assertEquals(secret, CrpSigning.encodeSecret(CrpSigning.decodeSecret(secret)))
    }

    @Test
    fun everyVectorReproduces() {
        val key = CrpSigning.decodeSecret(secret)
        assertEquals(4, Fixtures.vectors.size)
        for (v in Fixtures.vectors) {
            val body = v.body.toByteArray(Charsets.UTF_8)
            assertEquals(v.bodySha256, CrpSigning.sha256Hex(body), v.name)
            val canonical = CrpSigning.canonical(v.method, v.path, v.timestamp, body)
            assertEquals(v.canonical, canonical, v.name)
            assertEquals(v.signature, CrpSigning.sign(key, canonical), v.name)
        }
    }

    @Test
    fun headersCarrySenderTimestampAndSignature() {
        val v = Fixtures.vectors.first { it.method == "POST" }
        val creds = CrpCredentials("rk-1", "and-7b2f9c", secret)
        val h = CrpSigning.headers(creds, v.method, v.path, v.timestamp.toLong(), v.body.toByteArray())
        assertEquals("and-7b2f9c", h[CrpSigning.HEADER_SENDER])
        assertEquals(v.timestamp, h[CrpSigning.HEADER_TIMESTAMP])
        assertEquals(v.signature, h[CrpSigning.HEADER_SIGNATURE])
    }

    /** Our encoder produces the exact bytes in the vectors, so signatures match what is sent. */
    @Test
    fun encoderProducesTheVectorBodies() {
        val play = Fixtures.vectors.first { it.name == "post play command" }
        assertContentEquals(play.body.toByteArray(Charsets.UTF_8), Command.Play("cmd-1").encode())

        val load = Fixtures.vectors.first { it.name == "post load with unicode title" }
        val item = MediaItem("a1", "http://192.168.1.20:47631/m/abc/clip.mp4", Kind.VIDEO, Format.PROGRESSIVE, Container.MP4, title = "Café — día 1")
        val bytes = Command.Load("cmd-2", listOf(item)).encode()
        assertContentEquals(load.body.toByteArray(Charsets.UTF_8), bytes)
        assertEquals(load.bodySha256, CrpSigning.sha256Hex(bytes))
    }

    @Test
    fun malformedSecretsAreRefused() {
        assertFailsWith<IllegalArgumentException> { CrpSigning.decodeSecret("$secret=") }
        assertFailsWith<IllegalArgumentException> { CrpSigning.decodeSecret(secret.dropLast(1)) }
    }

    @Test
    fun clockOffsetUsesTheRoundTripMidpoint() {
        val c = ClockOffset()
        c.update(serverTime = 10_000, sentAtMs = 1_000, receivedAtMs = 1_200)
        assertEquals(8_900, c.offsetMs)
        assertEquals(10_100, c.receiverNow(1_200))
    }
}
