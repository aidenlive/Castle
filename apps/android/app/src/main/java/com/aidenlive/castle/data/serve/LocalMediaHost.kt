package com.aidenlive.castle.data.serve

import android.content.Context
import android.net.Uri
import com.aidenlive.castle.core.crp.Format
import com.aidenlive.castle.core.crp.MediaItem
import com.aidenlive.castle.core.media.MimeTypes
import com.aidenlive.castle.core.serve.HttpRelaySource
import com.aidenlive.castle.core.serve.MediaServer
import com.aidenlive.castle.core.serve.MediaSource
import com.aidenlive.castle.data.network.NetworkMonitor
import java.io.FileNotFoundException
import java.io.IOException
import java.io.InputStream
import java.net.Inet4Address
import java.util.concurrent.ConcurrentHashMap

/** Bytes from a content:// URI (Photo Picker, SAF, share sheet). */
class ContentUriSource(
    private val context: Context,
    private val uri: Uri,
    override val contentType: String,
    override val length: Long,
) : MediaSource {
    override fun open(offset: Long): InputStream {
        val afd = context.contentResolver.openAssetFileDescriptor(uri, "r") ?: throw FileNotFoundException(uri.toString())
        val input = afd.createInputStream()
        var remaining = offset
        while (remaining > 0) {
            val skipped = input.skip(remaining)
            if (skipped <= 0) {
                // Non-seekable providers: read through.
                if (input.read() < 0) break
                remaining--
            } else {
                remaining -= skipped
            }
        }
        return input
    }
}

/**
 * Serve module (architecture.md): owns the [MediaServer], bound to the Wi-Fi address only
 * (ADR 0010). Started on the first local item and stopped when the session ends.
 */
class LocalMediaHost(private val context: Context, private val network: NetworkMonitor) {
    private var server: MediaServer? = null
    private var boundTo: Inet4Address? = null
    private val sources = ConcurrentHashMap<String, Uri>()

    /** Web files relayed with their headers, by original URL → served URL (ADR 0011, DLNA). */
    private val relays = ConcurrentHashMap<String, String>()

    class NoLocalNetworkException : IOException("No Wi-Fi network to serve on")

    val active: Boolean @Synchronized get() = server?.isRunning == true

    /** Shares [uri] and returns the URL a receiver can fetch. */
    @Synchronized
    fun share(uri: Uri, displayName: String, mimeType: String, length: Long): String {
        val s = ensureServer()
        val served = s.register(ContentUriSource(context, uri, mimeType, length), displayName)
        val url = s.urlFor(served)
        sources[url] = uri
        return url
    }

    @Synchronized
    private fun ensureServer(): MediaServer {
        val lan = network.current ?: throw NoLocalNetworkException()
        var s = server
        if (s == null || !s.isRunning || boundTo != lan.address) {
            s?.stop()
            sources.clear()
            relays.clear()
            s = MediaServer(lan.address).also { it.start() }
            server = s
            boundTo = lan.address
        }
        return s
    }

    /**
     * For receivers that can't send request headers (DLNA): [item] with its URL replaced by
     * this phone's relay, which fetches the file with the headers. Only progressive files with
     * headers are relayed; anything else comes back unchanged. Blocking: call off the main thread.
     */
    fun relayed(item: MediaItem): MediaItem {
        if (item.headers.isEmpty() || item.format != Format.PROGRESSIVE) return item
        relays[item.url]?.let { return item.copy(url = it, headers = emptyMap()) }
        val source = HttpRelaySource.probe(item.url, item.headers, MimeTypes.forItem(item)) ?: return item
        val url = synchronized(this) {
            val s = try { ensureServer() } catch (_: NoLocalNetworkException) { return item }
            s.urlFor(s.register(source, item.title.ifBlank { "video" }))
        }
        relays[item.url] = url
        return item.copy(url = url, headers = emptyMap())
    }

    /** The content URI behind a served URL (thumbnails for the now-playing screen). */
    fun uriFor(url: String): Uri? = sources[url]

    /** Revokes every token whose URL isn't in [urls]. */
    @Synchronized
    fun retainOnly(urls: Set<String>) {
        val s = server ?: return
        for (url in sources.keys.toList()) {
            if (url !in urls) {
                sources.remove(url)
                Regex("/m/([0-9a-f]{32})/").find(url)?.groupValues?.get(1)?.let { s.revoke(it) }
            }
        }
        if (sources.isEmpty() && relays.isEmpty()) stop()
    }

    @Synchronized
    fun stop() {
        server?.stop()
        server = null
        boundTo = null
        sources.clear()
        relays.clear()
    }
}
