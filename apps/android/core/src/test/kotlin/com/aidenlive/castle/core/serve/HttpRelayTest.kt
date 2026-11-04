package com.aidenlive.castle.core.serve

import com.aidenlive.castle.core.media.StreamHeaders
import com.sun.net.httpserver.HttpServer
import org.junit.After
import org.junit.Before
import org.junit.Test
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Proxy
import java.net.URI
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** A site that only serves its file to requests with the right Referer, with byte ranges. */
class HttpRelayTest {
    private val body = ByteArray(1000) { (it % 251).toByte() }
    private lateinit var site: HttpServer
    private lateinit var url: String
    private val lo = InetAddress.getLoopbackAddress()

    @Before
    fun start() {
        site = HttpServer.create(InetSocketAddress(lo, 0), 0)
        site.createContext("/v/clip.mp4") { ex ->
            if (ex.requestHeaders.getFirst("Referer") != "https://www.site.example/watch") {
                ex.sendResponseHeaders(403, -1)
                ex.close()
                return@createContext
            }
            ex.responseHeaders.add("Content-Type", "video/mp4")
            ex.responseHeaders.add("Accept-Ranges", "bytes")
            val range = ex.requestHeaders.getFirst("Range")
            val m = range?.let { Regex("bytes=(\\d+)-(\\d*)").find(it) }
            if (m != null) {
                val start = m.groupValues[1].toInt()
                val end = m.groupValues[2].toIntOrNull()?.coerceAtMost(body.size - 1) ?: (body.size - 1)
                ex.responseHeaders.add("Content-Range", "bytes $start-$end/${body.size}")
                ex.sendResponseHeaders(206, (end - start + 1).toLong())
                ex.responseBody.use { it.write(body, start, end - start + 1) }
            } else {
                ex.sendResponseHeaders(200, body.size.toLong())
                ex.responseBody.use { it.write(body) }
            }
        }
        site.start()
        url = "http://127.0.0.1:${site.address.port}/v/clip.mp4"
    }

    @After
    fun stop() = site.stop(0)

    private val headers = mapOf("Referer" to "https://www.site.example/watch", "User-Agent" to "Castle-Test")

    @Test
    fun probesWhetherHeadersAreNeeded() {
        val without = HttpProbe.status(url, emptyMap())
        val with = HttpProbe.status(url, headers)
        assertEquals(403, without)
        assertEquals(206, with)
        assertTrue(StreamHeaders.needsHeaders(without, with))
        assertNull(HttpProbe.status("http://127.0.0.1:1/none", emptyMap()))
    }

    @Test
    fun relaysWithHeadersThroughTheMediaServer() {
        assertNull(HttpRelaySource.probe(url, emptyMap(), "video/mp4"))
        val src = assertNotNull(HttpRelaySource.probe(url, headers, "application/octet-stream"))
        assertEquals(1000, src.length)
        assertEquals("video/mp4", src.contentType)
        val server = MediaServer(lo, preferredPort = 47_900)
        server.start()
        try {
            val served = server.urlFor(server.register(src, "clip.mp4"))
            val conn = URI(served).toURL().openConnection(Proxy.NO_PROXY) as HttpURLConnection
            conn.setRequestProperty("Range", "bytes=500-")
            assertEquals(206, conn.responseCode)
            val got = conn.inputStream.use { it.readBytes() }
            assertContentEquals(body.copyOfRange(500, 1000), got)
        } finally {
            server.stop()
        }
    }
}
