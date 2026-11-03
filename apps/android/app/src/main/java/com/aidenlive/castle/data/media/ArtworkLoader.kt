package com.aidenlive.castle.data.media

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Build
import android.util.LruCache
import android.util.Size
import com.aidenlive.castle.core.crp.Kind
import com.aidenlive.castle.core.crp.MediaItem
import com.aidenlive.castle.core.media.UrlResolver
import com.aidenlive.castle.core.net.HttpRequest
import com.aidenlive.castle.core.net.UrlConnectionTransport
import com.aidenlive.castle.data.serve.LocalMediaHost
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Artwork for the now-playing screen: a local item's thumbnail from its content URI, or a
 * web item's `artworkUrl`. Small and cached; no image library.
 */
class ArtworkLoader(private val context: Context, private val host: LocalMediaHost) {
    private val cache = LruCache<String, Bitmap>(12)

    suspend fun load(item: MediaItem): Bitmap? = withContext(Dispatchers.IO) {
        cache.get(item.id)?.let { return@withContext it }
        val bmp = local(item) ?: remote(item)
        bmp?.also { cache.put(item.id, it) }
    }

    private fun local(item: MediaItem): Bitmap? {
        val uri = host.uriFor(item.url) ?: return null
        return try {
            if (Build.VERSION.SDK_INT >= 29) {
                context.contentResolver.loadThumbnail(uri, Size(SIZE, SIZE), null)
            } else if (item.kind == Kind.IMAGE) {
                context.contentResolver.openInputStream(uri)?.use { decodeSampled(it.readBytes()) }
            } else null
        } catch (_: Exception) {
            null
        }
    }

    private fun remote(item: MediaItem): Bitmap? {
        val url = item.artworkUrl ?: (if (item.kind == Kind.IMAGE) item.url else null) ?: return null
        if (!UrlResolver.isHttpUrl(url)) return null
        return try {
            val res = UrlConnectionTransport.execute(HttpRequest("GET", url, readTimeoutMs = 6_000, maxResponseBytes = 8 shl 20, followRedirects = true, useSystemProxy = true))
            if (res.status != 200) null else decodeSampled(res.body)
        } catch (_: Exception) {
            null
        }
    }

    private fun decodeSampled(bytes: ByteArray): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        var sample = 1
        while (bounds.outWidth / (sample * 2) >= SIZE && bounds.outHeight / (sample * 2) >= SIZE) sample *= 2
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = sample })
    }

    private companion object {
        const val SIZE = 720
    }
}
