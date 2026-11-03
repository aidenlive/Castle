package com.aidenlive.castle.core.serve

import java.io.BufferedInputStream
import java.io.ByteArrayInputStream
import java.io.File
import java.io.FileInputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.SocketException
import java.security.SecureRandom
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutorService
import java.util.concurrent.SynchronousQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit

/** Bytes the server can send. Android supplies one backed by ContentResolver. */
interface MediaSource {
    val contentType: String

    /** Total length in bytes, or -1 when unknown (then ranges are not offered). */
    val length: Long

    /** A stream positioned at [offset]. The server closes it. */
    @Throws(IOException::class)
    fun open(offset: Long): InputStream
}

class FileMediaSource(private val file: File, override val contentType: String) : MediaSource {
    override val length: Long get() = file.length()
    override fun open(offset: Long): InputStream = FileInputStream(file).also { s ->
        if (offset > 0) s.channel.position(offset)
    }
}

class BytesMediaSource(private val bytes: ByteArray, override val contentType: String) : MediaSource {
    override val length: Long get() = bytes.size.toLong()
    override fun open(offset: Long): InputStream = ByteArrayInputStream(bytes, offset.toInt(), bytes.size - offset.toInt())
}

/** One item the server is sharing: reachable at `/m/<token>/<name>`. */
data class ServedMedia(val token: String, val name: String, val path: String)

/**
 * HTTP/1.1 media server for local files (ADR 0010).
 *
 * - `GET` and `HEAD` only; one `Range` (`bytes=a-b`, `a-`, `-n`) → `206`; unsatisfiable → `416`.
 * - Paths are `/m/<128-bit random token>/<sanitised name>`; only registered tokens resolve.
 *   There is no listing: any other path is `404`.
 * - `Access-Control-Allow-Origin: *` on every response, for Cast receivers.
 * - Bound to one address (the Wi-Fi interface), never the wildcard.
 */
class MediaServer(
    private val bindAddress: InetAddress,
    private val preferredPort: Int = DEFAULT_PORT,
    private val maxConnections: Int = 16,
) {
    private val entries = ConcurrentHashMap<String, Pair<ServedMedia, MediaSource>>()
    private val random = SecureRandom()

    @Volatile private var server: ServerSocket? = null
    @Volatile private var pool: ExecutorService? = null
    private val sockets = ConcurrentHashMap.newKeySet<Socket>()

    val isRunning: Boolean get() = server?.isClosed == false

    /** The bound port; valid after [start]. */
    val port: Int get() = server?.localPort ?: throw IllegalStateException("Server is not running")

    /** Starts on [preferredPort] or the next free one (up to +20). Idempotent. */
    @Synchronized
    fun start(): Int {
        server?.let { if (!it.isClosed) return it.localPort }
        var lastError: IOException? = null
        for (p in preferredPort..preferredPort + 20) {
            try {
                val s = ServerSocket()
                s.reuseAddress = true
                s.bind(InetSocketAddress(bindAddress, p), 50)
                server = s
                val exec = ThreadPoolExecutor(1, maxConnections + 1, 30, TimeUnit.SECONDS, SynchronousQueue()) { r ->
                    Thread(r, "castle-media-server").apply { isDaemon = true }
                }
                pool = exec
                exec.execute { acceptLoop(s) }
                return s.localPort
            } catch (e: IOException) {
                lastError = e
            }
        }
        throw lastError ?: IOException("No free port")
    }

    /** Stops the server and forgets every token (tokens expire with the session). */
    @Synchronized
    fun stop() {
        entries.clear()
        try { server?.close() } catch (_: IOException) {}
        server = null
        for (s in sockets) try { s.close() } catch (_: IOException) {}
        sockets.clear()
        pool?.shutdownNow()
        pool = null
    }

    fun register(source: MediaSource, displayName: String): ServedMedia {
        val bytes = ByteArray(16)
        random.nextBytes(bytes)
        val token = com.aidenlive.castle.core.crp.CrpSigning.hex(bytes)
        val name = sanitizeName(displayName)
        val media = ServedMedia(token, name, "/m/$token/$name")
        entries[token] = media to source
        return media
    }

    fun revoke(token: String) { entries.remove(token) }

    fun revokeAll() = entries.clear()

    val registeredCount: Int get() = entries.size

    /** Absolute URL for a served item at this server's bound address. */
    fun urlFor(media: ServedMedia): String {
        val host = bindAddress.hostAddress.let { if (it.contains(':')) "[${it.substringBefore('%')}]" else it }
        return "http://$host:$port${media.path}"
    }

    private fun acceptLoop(s: ServerSocket) {
        while (!s.isClosed) {
            val client = try {
                s.accept()
            } catch (_: IOException) {
                break
            }
            if (sockets.size >= maxConnections) {
                try { client.close() } catch (_: IOException) {}
                continue
            }
            sockets += client
            try {
                pool?.execute { handle(client) } ?: client.close()
            } catch (_: Exception) {
                sockets -= client
                try { client.close() } catch (_: IOException) {}
            }
        }
    }

    private fun handle(socket: Socket) {
        try {
            socket.soTimeout = 20_000
            socket.tcpNoDelay = true
            val input = BufferedInputStream(socket.getInputStream(), 8192)
            val output = socket.getOutputStream().buffered(64 * 1024)
            while (!socket.isClosed) {
                val req = readRequest(input) ?: break
                val keepAlive = respond(req, output)
                output.flush()
                if (!keepAlive) break
            }
        } catch (_: SocketException) {
        } catch (_: IOException) {
        } finally {
            sockets -= socket
            try { socket.close() } catch (_: IOException) {}
        }
    }

    internal data class Request(val method: String, val target: String, val version: String, val headers: Map<String, String>) {
        fun header(name: String) = headers[name.lowercase()]
    }

    private fun readRequest(input: InputStream): Request? {
        val head = readHead(input) ?: return null
        val lines = head.split("\r\n")
        val parts = lines[0].split(' ')
        if (parts.size != 3) return Request("", "", "HTTP/1.0", emptyMap())
        val headers = HashMap<String, String>()
        for (l in lines.drop(1)) {
            val i = l.indexOf(':')
            if (i > 0) headers[l.substring(0, i).trim().lowercase()] = l.substring(i + 1).trim()
        }
        return Request(parts[0], parts[1], parts[2], headers)
    }

    /** Reads up to the blank line. Null on a clean close before any byte. */
    private fun readHead(input: InputStream): String? {
        val buf = StringBuilder()
        var matched = 0
        while (true) {
            val b = input.read()
            if (b < 0) return if (buf.isEmpty()) null else throw IOException("Truncated request")
            buf.append(b.toChar())
            if (buf.length > MAX_HEAD) throw IOException("Request head too large")
            matched = when {
                (matched == 0 || matched == 2) && b == '\r'.code -> matched + 1
                (matched == 1 || matched == 3) && b == '\n'.code -> matched + 1
                b == '\r'.code -> 1
                else -> 0
            }
            if (matched == 4) return buf.substring(0, buf.length - 4)
        }
    }

    /** Writes one response; returns whether the connection may be reused. */
    private fun respond(req: Request, out: OutputStream): Boolean {
        val http10 = req.version == "HTTP/1.0"
        val keepAlive = !http10 && !req.header("connection").equals("close", ignoreCase = true)
        if (req.method.isEmpty()) {
            writeHead(out, 400, "Bad Request", mapOf("Content-Length" to "0"), false)
            return false
        }
        if (req.method == "OPTIONS") {
            writeHead(out, 204, "No Content", mapOf(
                "Access-Control-Allow-Methods" to "GET, HEAD, OPTIONS",
                "Access-Control-Allow-Headers" to "Range, Content-Type",
                "Content-Length" to "0",
            ), keepAlive)
            return keepAlive
        }
        if (req.method != "GET" && req.method != "HEAD") {
            writeHead(out, 405, "Method Not Allowed", mapOf("Allow" to "GET, HEAD, OPTIONS", "Content-Length" to "0"), keepAlive)
            return keepAlive
        }
        val entry = lookup(req.target)
        if (entry == null) {
            val body = "Not found".toByteArray()
            writeHead(out, 404, "Not Found", mapOf("Content-Type" to "text/plain; charset=utf-8", "Content-Length" to body.size.toString()), keepAlive)
            if (req.method == "GET") out.write(body)
            return keepAlive
        }
        val source = entry.second
        val total = source.length
        val base = linkedMapOf("Content-Type" to source.contentType)
        if (req.header("getcontentfeatures.dlna.org") == "1") {
            base["contentFeatures.dlna.org"] = "DLNA.ORG_OP=${if (total >= 0) "01" else "00"};DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000"
        }
        base["transferMode.dlna.org"] = if (source.contentType.startsWith("image/")) "Interactive" else "Streaming"

        if (total < 0) {
            // Unknown length: stream to the end and close. Ranges cannot be honoured.
            base["Accept-Ranges"] = "none"
            writeHead(out, 200, "OK", base, false)
            if (req.method == "GET") source.open(0).use { copy(it, out, Long.MAX_VALUE) }
            return false
        }
        base["Accept-Ranges"] = "bytes"
        val range = req.header("range")?.let { parseRange(it, total) }
        when (range) {
            null -> {
                base["Content-Length"] = total.toString()
                writeHead(out, 200, "OK", base, keepAlive)
                if (req.method == "GET") source.open(0).use { copy(it, out, total) }
            }
            is RangeResult.Unsatisfiable -> {
                base.remove("Content-Type")
                base["Content-Range"] = "bytes */$total"
                base["Content-Length"] = "0"
                writeHead(out, 416, "Range Not Satisfiable", base, keepAlive)
            }
            is RangeResult.Ignore -> {
                base["Content-Length"] = total.toString()
                writeHead(out, 200, "OK", base, keepAlive)
                if (req.method == "GET") source.open(0).use { copy(it, out, total) }
            }
            is RangeResult.Satisfiable -> {
                val len = range.end - range.start + 1
                base["Content-Range"] = "bytes ${range.start}-${range.end}/$total"
                base["Content-Length"] = len.toString()
                writeHead(out, 206, "Partial Content", base, keepAlive)
                if (req.method == "GET") source.open(range.start).use { copy(it, out, len) }
            }
        }
        return keepAlive
    }

    private fun lookup(target: String): Pair<ServedMedia, MediaSource>? {
        val path = target.substringBefore('?')
        val m = PATH.matchEntire(path) ?: return null
        val entry = entries[m.groupValues[1]] ?: return null
        return if (entry.first.name == m.groupValues[2]) entry else null
    }

    private fun writeHead(out: OutputStream, code: Int, reason: String, headers: Map<String, String>, keepAlive: Boolean) {
        val sb = StringBuilder("HTTP/1.1 $code $reason\r\n")
        sb.append("Access-Control-Allow-Origin: *\r\n")
        sb.append("Access-Control-Expose-Headers: Content-Length, Content-Range, Accept-Ranges\r\n")
        sb.append("Cache-Control: no-store\r\n")
        sb.append("Server: Castle/0.1.0\r\n")
        for ((k, v) in headers) sb.append(k).append(": ").append(v).append("\r\n")
        sb.append("Connection: ").append(if (keepAlive) "keep-alive" else "close").append("\r\n\r\n")
        out.write(sb.toString().toByteArray(Charsets.ISO_8859_1))
    }

    private fun copy(input: InputStream, out: OutputStream, limit: Long) {
        val buf = ByteArray(64 * 1024)
        var remaining = limit
        while (remaining > 0) {
            val n = input.read(buf, 0, minOf(buf.size.toLong(), remaining).toInt())
            if (n < 0) break
            out.write(buf, 0, n)
            remaining -= n
        }
    }

    sealed interface RangeResult {
        data class Satisfiable(val start: Long, val end: Long) : RangeResult
        data object Unsatisfiable : RangeResult

        /** Malformed or multi-range: serve the whole entity (RFC 9110 allows ignoring Range). */
        data object Ignore : RangeResult
    }

    companion object {
        const val DEFAULT_PORT = 47631
        private const val MAX_HEAD = 16 * 1024
        private val PATH = Regex("^/m/([0-9a-f]{32})/([A-Za-z0-9._-]{1,120})$")

        fun parseRange(header: String, total: Long): RangeResult {
            val h = header.trim()
            if (!h.startsWith("bytes=", ignoreCase = true)) return RangeResult.Ignore
            val spec = h.substring(6).trim()
            if (spec.contains(',')) return RangeResult.Ignore
            val m = Regex("^(\\d*)-(\\d*)$").matchEntire(spec) ?: return RangeResult.Ignore
            val a = m.groupValues[1]
            val b = m.groupValues[2]
            if (a.isEmpty() && b.isEmpty()) return RangeResult.Ignore
            if (a.isEmpty()) {
                val suffix = b.toLongOrNull() ?: return RangeResult.Ignore
                if (suffix == 0L || total == 0L) return RangeResult.Unsatisfiable
                return RangeResult.Satisfiable(maxOf(0, total - suffix), total - 1)
            }
            val start = a.toLongOrNull() ?: return RangeResult.Ignore
            val end = if (b.isEmpty()) total - 1 else (b.toLongOrNull() ?: return RangeResult.Ignore)
            if (b.isNotEmpty() && end < start) return RangeResult.Ignore
            if (start >= total) return RangeResult.Unsatisfiable
            return RangeResult.Satisfiable(start, minOf(end, total - 1))
        }

        /** Keeps letters, digits, '.', '_' and '-'; keeps the extension; never empty. */
        fun sanitizeName(name: String): String {
            val base = name.substringAfterLast('/').substringAfterLast('\\')
            val cleaned = base.map { c -> if (c.isLetterOrDigit() && c.code < 128 || c == '.' || c == '_' || c == '-') c else '-' }
                .joinToString("")
                .replace(Regex("-{2,}"), "-")
                .replace(Regex("\\.{2,}"), ".")
                .trim('-', '.')
            if (cleaned.isEmpty()) return "media"
            if (cleaned.length <= 120) return cleaned
            val ext = cleaned.substringAfterLast('.', "").take(10)
            return if (ext.isNotEmpty()) cleaned.take(119 - ext.length).trimEnd('-', '.') + "." + ext else cleaned.take(120)
        }
    }
}
