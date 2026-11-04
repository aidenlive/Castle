package com.aidenlive.castle.core.serve

import java.io.FilterInputStream
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URI

/**
 * A web file the phone fetches with the headers a site requires and passes on to a receiver
 * that cannot send them itself (DLNA renderers; ADR 0011). Progressive files only: the
 * [MediaServer] serves byte ranges of it, each one a ranged request upstream.
 */
class HttpRelaySource(
    val url: String,
    private val headers: Map<String, String>,
    override val contentType: String,
    override val length: Long,
    private val timeoutMs: Int = 15_000,
) : MediaSource {
    override fun open(offset: Long): InputStream {
        val conn = HttpProbe.connect(url, headers, if (offset > 0) "bytes=$offset-" else null, timeoutMs)
        val code = conn.responseCode
        if (code !in 200..299) {
            conn.disconnect()
            throw IOException("The site answered $code")
        }
        val input = conn.inputStream
        if (offset > 0 && code == 200) {
            // The site ignored Range: read through to the offset.
            var left = offset
            while (left > 0) {
                val n = input.skip(left)
                if (n <= 0) { if (input.read() < 0) break; left-- } else left -= n
            }
        }
        return object : FilterInputStream(input) {
            override fun close() {
                try { super.close() } finally { conn.disconnect() }
            }
        }
    }

    companion object {
        /** Asks for the first byte to learn the length and type; null when the site refuses. */
        fun probe(url: String, headers: Map<String, String>, fallbackType: String, timeoutMs: Int = 10_000): HttpRelaySource? {
            val conn = try { HttpProbe.connect(url, headers, "bytes=0-0", timeoutMs) } catch (_: IOException) { return null }
            try {
                val code = conn.responseCode
                if (code !in 200..299) return null
                val total = when (code) {
                    206 -> conn.getHeaderField("Content-Range")?.substringAfterLast('/')?.trim()?.toLongOrNull() ?: -1L
                    else -> conn.getHeaderField("Content-Length")?.trim()?.toLongOrNull() ?: -1L
                }
                val type = conn.contentType?.substringBefore(';')?.trim()?.takeIf { it.contains('/') && !it.endsWith("octet-stream") } ?: fallbackType
                return HttpRelaySource(url, headers, type, total)
            } catch (_: IOException) {
                return null
            } finally {
                conn.disconnect()
            }
        }
    }
}

/** Minimal requests for checking whether a stream answers, with or without its headers. */
object HttpProbe {
    fun connect(url: String, headers: Map<String, String>, range: String?, timeoutMs: Int): HttpURLConnection {
        val conn = URI(url).toURL().openConnection() as HttpURLConnection
        conn.instanceFollowRedirects = true
        conn.connectTimeout = timeoutMs
        conn.readTimeout = timeoutMs
        conn.useCaches = false
        for ((k, v) in headers) conn.setRequestProperty(k, v)
        if (range != null) conn.setRequestProperty("Range", range)
        return conn
    }

    /** The status of a one-byte request, or null when the site can't be reached. Reads no body. */
    fun status(url: String, headers: Map<String, String>, timeoutMs: Int = 8_000): Int? = try {
        val conn = connect(url, headers, "bytes=0-0", timeoutMs)
        try { conn.responseCode } finally { conn.disconnect() }
    } catch (_: IOException) {
        null
    } catch (_: IllegalArgumentException) {
        null
    }

    /** The first [max] bytes as text (a manifest), or null. */
    fun text(url: String, headers: Map<String, String>, max: Int = 256 * 1024, timeoutMs: Int = 8_000): String? = try {
        val conn = connect(url, headers, null, timeoutMs)
        try {
            if (conn.responseCode !in 200..299) null else conn.inputStream.use { input ->
                val out = java.io.ByteArrayOutputStream()
                val buf = ByteArray(8192)
                while (out.size() < max) {
                    val n = input.read(buf, 0, minOf(buf.size, max - out.size()))
                    if (n < 0) break
                    out.write(buf, 0, n)
                }
                out.toString("UTF-8")
            }
        } finally {
            conn.disconnect()
        }
    } catch (_: IOException) {
        null
    } catch (_: IllegalArgumentException) {
        null
    }
}
