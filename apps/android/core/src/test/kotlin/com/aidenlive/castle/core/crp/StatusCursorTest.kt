package com.aidenlive.castle.core.crp

import com.aidenlive.castle.core.Fixtures
import com.aidenlive.castle.core.json.CrpJson
import com.aidenlive.castle.core.net.HttpRequest
import com.aidenlive.castle.core.net.HttpResponse
import org.junit.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class StatusCursorTest {
    private fun status(seq: Long, boot: String?) =
        Status(seq = seq, state = PlaybackState.PLAYING, positionMs = 0, queue = emptyList(), repeat = RepeatMode.OFF, updatedAt = 1, bootId = boot)

    @Test
    fun keepsTheNewestBySeq() {
        val c = StatusCursor()
        assertNull(c.since)
        assertTrue(c.accept(status(5, "b1")))
        assertFalse(c.accept(status(4, "b1")), "a late, older answer is ignored")
        assertTrue(c.accept(status(6, "b1")))
        assertEquals(6, c.since)
    }

    @Test
    fun newBootIdResetsTheCursor() {
        val c = StatusCursor()
        c.accept(status(900, "b1"))
        assertTrue(c.accept(status(0, "b2")), "receiver restarted: seq starts again")
        assertEquals(0, c.since)
    }

    @Test
    fun missingBootIdIsTolerated() {
        val c = StatusCursor()
        c.accept(status(10, null))
        assertFalse(c.accept(status(3, "b1")))
        assertTrue(c.accept(status(11, "b1")))
    }

    @Test
    fun bootIdIsDecodedFromTheFixture() {
        val s = Status.decode(Fixtures.cases.first { it.name == "status with a bootId" }.message)
        assertEquals("b-7f3a", s.bootId)
        assertEquals(s, Status.decode(s.toJson()))
    }

    @Test
    fun unpairedClientSendsUnsignedOnlyWhenPairingIsNotRequired() {
        val open = CrpJson.parse("""{"protocol":"crp","versions":[1],"receiver":{"id":"desk-01","name":"Studio","platform":"desktop","appVersion":"1.4.0"},"capabilities":{"kinds":["video"],"formats":["hls"],"containers":[],"queue":false,"seek":true,"volume":true},"pairing":{"required":false,"methods":[]},"serverTime":0,"bootId":"b1"}""")
        val statusJson = """{"seq":1,"state":"idle","positionMs":0,"queue":[],"repeat":"off","updatedAt":1}"""
        val seen = mutableListOf<HttpRequest>()
        val client = CrpClient("h", transport = { r ->
            seen += r
            val body = if (r.url.endsWith("/info")) CrpJson.write(open) else statusJson
            HttpResponse(200, emptyMap(), body.toByteArray(), r.url)
        })
        assertFailsWith<CrpException.LocalRefusal> { client.status() }
        assertEquals("b1", client.info().bootId)
        client.status()
        assertNull(seen.last().headers[CrpSigning.HEADER_SIGNATURE])
    }
}
