package com.aidenlive.castle.data.serve

import android.content.Context
import android.net.Uri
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

    class NoLocalNetworkException : IOException("No Wi-Fi network to serve on")

    val active: Boolean @Synchronized get() = server?.isRunning == true

    /** Shares [uri] and returns the URL a receiver can fetch. */
    @Synchronized
    fun share(uri: Uri, displayName: String, mimeType: String, length: Long): String {
        val lan = network.current ?: throw NoLocalNetworkException()
        var s = server
        if (s == null || !s.isRunning || boundTo != lan.address) {
            s?.stop()
            sources.clear()
            s = MediaServer(lan.address).also { it.start() }
            server = s
            boundTo = lan.address
        }
        val served = s.register(ContentUriSource(context, uri, mimeType, length), displayName)
        val url = s.urlFor(served)
        sources[url] = uri
        return url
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
        if (sources.isEmpty()) stop()
    }

    @Synchronized
    fun stop() {
        server?.stop()
        server = null
        boundTo = null
        sources.clear()
    }
}
