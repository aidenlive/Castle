package com.aidenlive.castle.core.net

import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.Proxy
import java.net.URI

data class HttpRequest(
    val method: String,
    val url: String,
    val headers: Map<String, String> = emptyMap(),
    val body: ByteArray? = null,
    val connectTimeoutMs: Int = 3_000,
    val readTimeoutMs: Int = 5_000,
    /** Responses larger than this are refused, so a misbehaving device cannot exhaust memory. */
    val maxResponseBytes: Int = 1 shl 20,
    val followRedirects: Boolean = false,
    /** LAN devices are reached directly; web pages may use the system proxy. */
    val useSystemProxy: Boolean = false,
)

class HttpResponse(val status: Int, headers: Map<String, String>, val body: ByteArray, val finalUrl: String) {
    /** Header names lower-cased. */
    val headers: Map<String, String> = headers.mapKeys { it.key.lowercase() }
    fun header(name: String): String? = headers[name.lowercase()]
    val text: String get() = body.toString(Charsets.UTF_8)
}

class ResponseTooLargeException(limit: Int) : IOException("Response is larger than $limit bytes")

/** Blocking HTTP. Implementations must be safe to call from several threads. */
fun interface HttpTransport {
    @Throws(IOException::class)
    fun execute(request: HttpRequest): HttpResponse
}

/** [HttpTransport] over [HttpURLConnection]: present on the JVM and on Android. */
object UrlConnectionTransport : HttpTransport {
    override fun execute(request: HttpRequest): HttpResponse {
        val u = URI(request.url).toURL()
        val conn = (if (request.useSystemProxy) u.openConnection() else u.openConnection(Proxy.NO_PROXY)) as HttpURLConnection
        try {
            conn.instanceFollowRedirects = request.followRedirects
            conn.connectTimeout = request.connectTimeoutMs
            conn.readTimeout = request.readTimeoutMs
            conn.requestMethod = request.method
            conn.useCaches = false
            for ((k, v) in request.headers) conn.setRequestProperty(k, v)
            val body = request.body
            if (body != null) {
                conn.doOutput = true
                conn.setFixedLengthStreamingMode(body.size)
                conn.outputStream.use { it.write(body) }
            }
            val status = conn.responseCode
            val stream: InputStream? = if (status >= 400) conn.errorStream else try {
                conn.inputStream
            } catch (_: IOException) {
                conn.errorStream
            }
            val bytes = stream?.use { readLimited(it, request.maxResponseBytes) } ?: ByteArray(0)
            val headers = LinkedHashMap<String, String>()
            for ((k, v) in conn.headerFields) if (k != null && v != null && v.isNotEmpty()) headers[k] = v.joinToString(", ")
            return HttpResponse(status, headers, bytes, conn.url.toString())
        } finally {
            conn.disconnect()
        }
    }

    fun readLimited(input: InputStream, limit: Int): ByteArray {
        val out = ByteArrayOutputStream()
        val buf = ByteArray(8192)
        var total = 0
        while (true) {
            val n = input.read(buf)
            if (n < 0) break
            total += n
            if (total > limit) throw ResponseTooLargeException(limit)
            out.write(buf, 0, n)
        }
        return out.toByteArray()
    }
}
