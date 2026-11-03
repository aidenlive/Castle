package com.aidenlive.castle.core.serve

import org.junit.After
import org.junit.Before
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.Proxy
import java.net.Socket
import java.net.URI
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** Range behaviour over a real loopback socket (ADR 0010). */
class MediaServerTest {
    private val data = ByteArray(1000) { (it % 251).toByte() }
    private lateinit var server: MediaServer
    private lateinit var media: ServedMedia

    @Before
    fun setUp() {
        server = MediaServer(InetAddress.getLoopbackAddress(), preferredPort = 0)
        server.start()
        media = server.register(BytesMediaSource(data, "video/mp4"), "Beach, July.mp4")
    }

    @After
    fun tearDown() = server.stop()

    private class Raw(val status: Int, val headers: Map<String, String>, val body: ByteArray)

    /** Sends raw requests on one connection and reads each response. */
    private fun exchange(vararg requests: String): List<Raw> {
        Socket(InetAddress.getLoopbackAddress(), server.port).use { s ->
            s.soTimeout = 5_000
            val out = s.getOutputStream()
            val input = s.getInputStream().buffered()
            return requests.map { req ->
                out.write(req.toByteArray(Charsets.ISO_8859_1))
                out.flush()
                readResponse(input, req.startsWith("HEAD"))
            }
        }
    }

    private fun readResponse(input: InputStream, head: Boolean): Raw {
        val line = StringBuilder()
        val lines = mutableListOf<String>()
        while (true) {
            val b = input.read()
            require(b >= 0) { "connection closed" }
            if (b == '\n'.code) {
                val l = line.toString().trimEnd('\r')
                line.clear()
                if (l.isEmpty()) break
                lines += l
            } else line.append(b.toChar())
        }
        val status = lines[0].split(' ')[1].toInt()
        val headers = lines.drop(1).associate { it.substringBefore(':').lowercase() to it.substringAfter(':').trim() }
        val len = if (head) 0 else headers["content-length"]?.toInt() ?: 0
        val body = ByteArray(len)
        var read = 0
        while (read < len) {
            val n = input.read(body, read, len - read)
            require(n >= 0)
            read += n
        }
        return Raw(status, headers, body)
    }

    private fun get(path: String, extra: String = "") = "GET $path HTTP/1.1\r\nHost: x\r\n$extra\r\n"

    @Test
    fun pathHasA128BitTokenAndSanitisedName() {
        assertTrue(Regex("^/m/[0-9a-f]{32}/Beach-July\\.mp4$").matches(media.path), media.path)
        assertTrue(server.urlFor(media).startsWith("http://127.0.0.1:"))
    }

    @Test
    fun servesTheWholeFile() {
        val r = exchange(get(media.path)).single()
        assertEquals(200, r.status)
        assertEquals("video/mp4", r.headers["content-type"])
        assertEquals("1000", r.headers["content-length"])
        assertEquals("bytes", r.headers["accept-ranges"])
        assertEquals("*", r.headers["access-control-allow-origin"])
        assertContentEquals(data, r.body)
    }

    @Test
    fun headSendsHeadersOnly() {
        val r = exchange("HEAD ${media.path} HTTP/1.1\r\nHost: x\r\n\r\n", get(media.path, "Range: bytes=0-0\r\n"))
        assertEquals(200, r[0].status)
        assertEquals("1000", r[0].headers["content-length"])
        // The next response on the same connection is intact, so HEAD wrote no body.
        assertEquals(206, r[1].status)
        assertContentEquals(byteArrayOf(data[0]), r[1].body)
    }

    @Test
    fun servesASingleRange() {
        val r = exchange(get(media.path, "Range: bytes=10-19\r\n")).single()
        assertEquals(206, r.status)
        assertEquals("bytes 10-19/1000", r.headers["content-range"])
        assertEquals("10", r.headers["content-length"])
        assertContentEquals(data.copyOfRange(10, 20), r.body)
    }

    @Test
    fun servesOpenEndedAndSuffixRanges() {
        val (open, suffix, clamp) = exchange(
            get(media.path, "Range: bytes=990-\r\n"),
            get(media.path, "Range: bytes=-5\r\n"),
            get(media.path, "Range: bytes=995-5000\r\n"),
        )
        assertEquals("bytes 990-999/1000", open.headers["content-range"])
        assertContentEquals(data.copyOfRange(990, 1000), open.body)
        assertEquals("bytes 995-999/1000", suffix.headers["content-range"])
        assertContentEquals(data.copyOfRange(995, 1000), suffix.body)
        assertEquals("bytes 995-999/1000", clamp.headers["content-range"])
    }

    @Test
    fun unsatisfiableRangeIs416() {
        val r = exchange(get(media.path, "Range: bytes=1000-\r\n")).single()
        assertEquals(416, r.status)
        assertEquals("bytes */1000", r.headers["content-range"])
    }

    @Test
    fun multipleRangesFallBackToTheWholeFile() {
        val r = exchange(get(media.path, "Range: bytes=0-1,5-6\r\n")).single()
        assertEquals(200, r.status)
        assertEquals(1000, r.body.size)
    }

    @Test
    fun unknownTokensWrongNamesAndListingsAre404() {
        val wrongToken = media.path.replace(media.token, "0".repeat(32))
        val wrongName = media.path.replaceAfterLast('/', "other.mp4")
        val rs = exchange(get(wrongToken), get(wrongName), get("/"), get("/m/"), get("/m/${media.token}/"))
        assertEquals(listOf(404, 404, 404, 404, 404), rs.map { it.status })
    }

    @Test
    fun otherMethodsAre405() {
        val r = exchange("POST ${media.path} HTTP/1.1\r\nHost: x\r\nContent-Length: 0\r\n\r\n").single()
        assertEquals(405, r.status)
        assertEquals("GET, HEAD, OPTIONS", r.headers["allow"])
    }

    @Test
    fun revokedTokensStopWorking() {
        server.revoke(media.token)
        assertEquals(404, exchange(get(media.path)).single().status)
    }

    @Test
    fun dlnaContentFeaturesWhenAsked() {
        val r = exchange(get(media.path, "getcontentFeatures.dlna.org: 1\r\n")).single()
        assertTrue(r.headers["contentfeatures.dlna.org"]!!.startsWith("DLNA.ORG_OP=01"))
        assertEquals("Streaming", r.headers["transfermode.dlna.org"])
    }

    @Test
    fun worksWithHttpUrlConnection() {
        val conn = URI(server.urlFor(media)).toURL().openConnection(Proxy.NO_PROXY) as HttpURLConnection
        conn.setRequestProperty("Range", "bytes=100-199")
        assertEquals(206, conn.responseCode)
        val out = ByteArrayOutputStream()
        conn.inputStream.use { it.copyTo(out) }
        assertContentEquals(data.copyOfRange(100, 200), out.toByteArray())
    }

    @Test
    fun stopForgetsTokens() {
        server.stop()
        assertFalse(server.isRunning)
        assertEquals(0, server.registeredCount)
    }

    @Test
    fun rangeParserEdgeCases() {
        assertEquals(MediaServer.RangeResult.Satisfiable(0, 999), MediaServer.parseRange("bytes=0-", 1000))
        assertEquals(MediaServer.RangeResult.Satisfiable(0, 999), MediaServer.parseRange("bytes=-5000", 1000))
        assertEquals(MediaServer.RangeResult.Unsatisfiable, MediaServer.parseRange("bytes=-0", 1000))
        assertEquals(MediaServer.RangeResult.Ignore, MediaServer.parseRange("bytes=5-1", 1000))
        assertEquals(MediaServer.RangeResult.Ignore, MediaServer.parseRange("items=0-1", 1000))
        assertEquals(MediaServer.RangeResult.Ignore, MediaServer.parseRange("bytes=-", 1000))
    }

    @Test
    fun namesAreSanitised() {
        assertEquals("IMG_0003.HEIC", MediaServer.sanitizeName("IMG_0003.HEIC"))
        assertEquals("Caf-d-a-1.mp4", MediaServer.sanitizeName("Café día 1.mp4"))
        assertEquals("passwd", MediaServer.sanitizeName("../../etc/passwd"))
        assertEquals("media", MediaServer.sanitizeName("///"))
        val long = MediaServer.sanitizeName("a".repeat(300) + ".mp4")
        assertTrue(long.length <= 120 && long.endsWith(".mp4"))
    }
}
