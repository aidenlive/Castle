package com.aidenlive.castle.core.crp

import com.aidenlive.castle.core.Fixtures
import com.aidenlive.castle.core.json.CrpJson
import com.aidenlive.castle.core.json.JsonString
import com.aidenlive.castle.core.net.HttpRequest
import com.aidenlive.castle.core.net.HttpResponse
import com.aidenlive.castle.core.net.HttpTransport
import org.junit.Test
import java.io.IOException
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertIs
import kotlin.test.assertNull
import kotlin.test.assertTrue

class CrpClientTest {
    private val secret = (Fixtures.signing["secret"] as JsonString).value
    private val infoJson = CrpJson.write(Fixtures.cases.first { it.name == "info from a Roku receiver" }.message)
    private val statusJson = """{"seq":3,"state":"playing","positionMs":0,"queue":[],"repeat":"off","updatedAt":1}"""

    private class Fake(val handler: (HttpRequest) -> HttpResponse) : HttpTransport {
        val requests = mutableListOf<HttpRequest>()
        override fun execute(request: HttpRequest): HttpResponse {
            requests += request
            return handler(request)
        }
    }

    private fun ok(body: String, status: Int = 200) = HttpResponse(status, mapOf("X-CRP-Version" to "1"), body.toByteArray(), "")

    @Test
    fun infoMeasuresTheClockOffset() {
        var now = 1_793_750_399_000L
        val fake = Fake { now += 100; ok(infoJson) }
        val client = CrpClient("192.168.1.40", transport = fake, clock = { now })
        val info = client.info()
        assertEquals("Living Room", info.receiver.name)
        assertEquals("http://192.168.1.40:47630/crp/v1/info", fake.requests.single().url)
        // sent at …399000, received at …399100: midpoint …399050; serverTime …400000.
        assertEquals(950, client.clockOffset.offsetMs)
    }

    @Test
    fun signedRequestsCarryVerifiableHeaders() {
        val fake = Fake { ok(statusJson) }
        val client = CrpClient("10.0.0.5", 47630, fake, clock = { 1_793_750_400_000L })
        client.credentials = CrpCredentials("rk-1", "and-1", secret)
        client.status(since = 41, waitMs = 20_000)
        val r = fake.requests.single()
        assertEquals("http://10.0.0.5:47630/crp/v1/status?since=41&waitMs=20000", r.url)
        assertEquals("and-1", r.headers[CrpSigning.HEADER_SENDER])
        assertEquals("1793750400000", r.headers[CrpSigning.HEADER_TIMESTAMP])
        // Same method, path, timestamp and empty body as the first signing vector.
        assertEquals(Fixtures.vectors.first().signature, r.headers[CrpSigning.HEADER_SIGNATURE])
        assertTrue(r.readTimeoutMs > 20_000, "long-poll read timeout must exceed waitMs")
    }

    @Test
    fun waitMsIsClampedToTheProtocolMaximum() {
        val fake = Fake { ok(statusJson) }
        val client = CrpClient("h", transport = fake).apply { credentials = CrpCredentials("r", "s", secret) }
        client.status(since = 1, waitMs = 60_000)
        assertTrue(fake.requests.single().url.endsWith("waitMs=25000"))
    }

    @Test
    fun signedCallsNeedCredentials() {
        val client = CrpClient("h", transport = Fake { ok(statusJson) })
        val e = assertFailsWith<CrpException.LocalRefusal> { client.status() }
        assertEquals(CrpFailure.REFUSED_LOCALLY, e.failure)
    }

    @Test
    fun errorBodiesBecomeTypedErrors() {
        val client = CrpClient("h", transport = Fake {
            ok("""{"error":{"code":"pin_mismatch","message":"That PIN doesn't match the one on the TV."}}""", 403)
        })
        val e = assertFailsWith<CrpException.Remote> {
            client.pairConfirm(PairConfirmRequest.WithPin(SenderIdentity("and-1", "Pixel", Platform.ANDROID), "p-1", "0427"))
        }
        assertEquals(ErrorCode.PIN_MISMATCH, e.code)
        assertEquals(CrpFailure.PIN_MISMATCH, e.failure)
        assertEquals("That PIN doesn't match the one on the TV.", e.serverMessage)
    }

    @Test
    fun unknownErrorCodesFallBackToHttpStatus() {
        val client = CrpClient("h", transport = Fake { ok("""{"error":{"code":"teapot","message":"No."}}""", 410) })
        val e = assertFailsWith<CrpException.Remote> { client.pairStart(SenderIdentity("and-1", "Pixel", Platform.ANDROID)) }
        assertNull(e.code)
        assertEquals(CrpFailure.EXPIRED, e.failure)
        val e2 = assertFailsWith<CrpException.Remote> {
            CrpClient("h", transport = Fake { ok("<html>oops</html>", 429) }).info()
        }
        assertEquals(CrpFailure.RATE_LIMITED, e2.failure)
    }

    @Test
    fun malformedSuccessBodiesAreInvalidResponses() {
        assertFailsWith<CrpException.InvalidResponse> { CrpClient("h", transport = Fake { ok("{not json") }).info() }
        assertFailsWith<CrpException.InvalidResponse> { CrpClient("h", transport = Fake { ok("""{"protocol":"crp"}""") }).info() }
    }

    @Test
    fun networkFailuresAreTransportErrors() {
        val e = assertFailsWith<CrpException.Transport> { CrpClient("h", transport = Fake { throw IOException("refused") }).info() }
        assertEquals(CrpFailure.UNREACHABLE, e.failure)
    }

    @Test
    fun commandsRetryOnceWithTheSameId() {
        var calls = 0
        val fake = Fake {
            calls++
            if (calls == 1) throw IOException("reset") else ok("""{"id":"cmd-1","ok":true,"status":$statusJson}""")
        }
        val client = CrpClient("h", transport = fake).apply { credentials = CrpCredentials("r", "s", secret) }
        val result = client.send(Command.Play("cmd-1"))
        assertEquals("cmd-1", result.id)
        assertEquals(2, fake.requests.size)
        assertEquals(String(fake.requests[0].body!!), String(fake.requests[1].body!!))
        assertEquals("application/json; charset=utf-8", fake.requests[0].headers["Content-Type"])
    }

    @Test
    fun resultForAnotherCommandIsRejected() {
        val client = CrpClient("h", transport = Fake { ok("""{"id":"other","ok":true,"status":$statusJson}""") })
            .apply { credentials = CrpCredentials("r", "s", secret) }
        assertFailsWith<CrpException.InvalidResponse> { client.send(Command.Play("cmd-1")) }
    }

    @Test
    fun oversizedCommandsAreRefusedBeforeSending() {
        val fake = Fake { error("must not send") }
        val client = CrpClient("h", transport = fake).apply { credentials = CrpCredentials("r", "s", secret) }
        val items = (0 until 200).map { MediaItem("i$it", "https://example.org/" + "a".repeat(400), Kind.VIDEO, Format.HLS, title = "T$it") }
        assertFailsWith<CrpException.LocalRefusal> { client.send(Command.Load("c", items)) }
        assertTrue(fake.requests.isEmpty())
    }

    @Test
    fun unpairAccepts204() {
        val fake = Fake { HttpResponse(204, emptyMap(), ByteArray(0), "") }
        val client = CrpClient("h", transport = fake).apply { credentials = CrpCredentials("r", "s", secret) }
        client.unpair()
        assertEquals("DELETE", fake.requests.single().method)
    }

    @Test
    fun commandIdsAreValidAndUnique() {
        val client = CrpClient("h", transport = Fake { ok("") })
        val ids = (0 until 100).map { client.newCommandId() }
        assertEquals(100, ids.toSet().size)
        assertTrue(ids.all { it.length <= 64 && Regex("^[A-Za-z0-9._:-]+$").matches(it) })
    }

    @Test
    fun ipv6HostsAreBracketed() {
        val fake = Fake { ok(infoJson) }
        CrpClient("fe80::1", transport = fake).info()
        assertEquals("http://[fe80::1]:47630/crp/v1/info", fake.requests.single().url)
        assertIs<Info>(Info.decode(CrpJson.parse(infoJson)))
    }
}
