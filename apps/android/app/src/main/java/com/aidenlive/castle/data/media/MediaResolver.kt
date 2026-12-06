package com.aidenlive.castle.data.media

import android.content.Context
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.provider.OpenableColumns
import com.aidenlive.castle.core.crp.Format
import com.aidenlive.castle.core.crp.Kind
import com.aidenlive.castle.core.crp.MediaItem
import com.aidenlive.castle.core.crp.Origin
import com.aidenlive.castle.core.media.ManifestInspector
import com.aidenlive.castle.core.media.MediaDraft
import com.aidenlive.castle.core.media.MediaProbe
import com.aidenlive.castle.core.media.MimeTypes
import com.aidenlive.castle.core.media.Resolution
import com.aidenlive.castle.core.media.StreamHeaders
import com.aidenlive.castle.core.media.UrlResolver
import com.aidenlive.castle.core.serve.HttpProbe
import com.aidenlive.castle.data.serve.LocalMediaHost
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URI
import java.security.SecureRandom

/** A source item ready to check and send, or the reason it can't be. */
sealed interface Resolved {
    data class Ok(val item: MediaItem, val probe: MediaProbe?) : Resolved
    data class Refused(val title: String, val reason: RefusalReason, val message: String? = null) : Resolved

    /** Several finds on one page (ADR 0011 step 2), best first: the person chooses one. */
    data class Choices(val pageUrl: String, val finds: List<MediaDraft>) : Resolved

    /** Nothing found without running the page: offer Find video for [pageUrl]. */
    data class NeedsBrowser(val pageUrl: String) : Resolved

    /** A site that plays only in its own app: name it and offer to open [url] there. */
    data class ProtectedSite(val siteName: String, val url: String, val message: String) : Resolved
}

enum class RefusalReason { UNSUPPORTED_FILE, UNREADABLE, NO_WIFI, NOT_A_LINK, NO_MEDIA_ON_PAGE, PROTECTED, UNREACHABLE_LINK }

/**
 * Media module (architecture.md): turns photos, files, share-sheet items and URLs into
 * CRP [MediaItem]s. Local files are served by [LocalMediaHost]; web URLs are passed to the
 * receiver as they are, after reading the page without running it (ADR 0011 steps 1–2).
 * Step 3, Find video, lives in ui/findvideo.
 */
class MediaResolver(private val context: Context, private val host: LocalMediaHost) {
    private val random = SecureRandom()

    private fun newId(prefix: String): String {
        val a = "0123456789abcdefghijklmnopqrstuvwxyz"
        return prefix + (1..10).map { a[random.nextInt(a.length)] }.joinToString("")
    }

    suspend fun fromUris(uris: List<Uri>, photoSeconds: Int): List<Resolved> = withContext(Dispatchers.IO) {
        uris.map { fromUri(it, photoSeconds) }
    }

    private fun fromUri(uri: Uri, photoSeconds: Int): Resolved {
        val cr = context.contentResolver
        // Files picked through SAF keep their grant across restarts; other URIs simply refuse this.
        try {
            cr.takePersistableUriPermission(uri, android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION)
        } catch (_: SecurityException) {
        }
        var name: String? = null
        var size = -1L
        try {
            cr.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)?.use { c ->
                if (c.moveToFirst()) {
                    val ni = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    val si = c.getColumnIndex(OpenableColumns.SIZE)
                    if (ni >= 0 && !c.isNull(ni)) name = c.getString(ni)
                    if (si >= 0 && !c.isNull(si)) size = c.getLong(si)
                }
            }
        } catch (e: SecurityException) {
            return Resolved.Refused(uri.lastPathSegment ?: "File", RefusalReason.UNREADABLE)
        }
        val displayName = name ?: uri.lastPathSegment ?: "media"
        val mime = MimeTypes.normalize(cr.getType(uri))
        val kc = MimeTypes.kindAndContainerForMime(mime) ?: MimeTypes.kindAndContainerForExtension(MimeTypes.extensionOf(displayName))
            ?: return Resolved.Refused(displayName, RefusalReason.UNSUPPORTED_FILE)
        val (kind, container) = kc
        val probe = if (kind == Kind.IMAGE) null else probe(uri)
        val url = try {
            host.share(uri, displayName, mime ?: MimeTypes.forItem(dummy(kind, container)), size)
        } catch (e: LocalMediaHost.NoLocalNetworkException) {
            return Resolved.Refused(displayName, RefusalReason.NO_WIFI)
        } catch (e: IOException) {
            return Resolved.Refused(displayName, RefusalReason.UNREADABLE, e.message)
        }
        val title = displayName.substringBeforeLast('.').ifBlank { displayName }.take(200)
        return Resolved.Ok(
            MediaItem(
                id = newId("l-"),
                url = url,
                kind = kind,
                format = Format.PROGRESSIVE,
                container = container,
                mimeType = mime?.takeIf { it.length <= 127 },
                title = title,
                durationMs = probe?.second,
                imageDurationMs = if (kind == Kind.IMAGE) photoSeconds * 1000 else null,
                origin = Origin.LOCAL,
            ),
            probe?.first,
        )
    }

    private fun dummy(kind: Kind, container: com.aidenlive.castle.core.crp.Container) =
        MediaItem("x", "http://x/", kind, Format.PROGRESSIVE, container, title = "x")

    /** Codec, height, bit depth and duration from the container, without decoding. */
    private fun probe(uri: Uri): Pair<MediaProbe, Long?>? {
        val ex = MediaExtractor()
        return try {
            ex.setDataSource(context, uri, null)
            var video: String? = null
            var audio: String? = null
            var height: Int? = null
            var depth: Int? = null
            var durationUs: Long? = null
            for (i in 0 until ex.trackCount) {
                val f = ex.getTrackFormat(i)
                val m = f.getString(MediaFormat.KEY_MIME) ?: continue
                if (f.containsKey(MediaFormat.KEY_DURATION)) durationUs = maxOf(durationUs ?: 0, f.getLong(MediaFormat.KEY_DURATION))
                if (m.startsWith("video/") && video == null) {
                    video = videoCodec(m)
                    if (f.containsKey(MediaFormat.KEY_HEIGHT)) height = f.getInteger(MediaFormat.KEY_HEIGHT)
                    if (f.containsKey(MediaFormat.KEY_PROFILE) && m == MediaFormat.MIMETYPE_VIDEO_HEVC) {
                        val p = f.getInteger(MediaFormat.KEY_PROFILE)
                        if (p == MediaCodecInfo.CodecProfileLevel.HEVCProfileMain10 ||
                            p == MediaCodecInfo.CodecProfileLevel.HEVCProfileMain10HDR10 ||
                            p == MediaCodecInfo.CodecProfileLevel.HEVCProfileMain10HDR10Plus
                        ) depth = 10
                    }
                } else if (m.startsWith("audio/") && audio == null) {
                    audio = audioCodec(m)
                }
            }
            MediaProbe(video, audio, height, depth) to durationUs?.let { it / 1000 }
        } catch (e: IOException) {
            null
        } catch (e: IllegalArgumentException) {
            null
        } finally {
            ex.release()
        }
    }

    private fun videoCodec(m: String) = when (m) {
        MediaFormat.MIMETYPE_VIDEO_AVC -> "h264"
        MediaFormat.MIMETYPE_VIDEO_HEVC -> "hevc"
        MediaFormat.MIMETYPE_VIDEO_VP9 -> "vp9"
        MediaFormat.MIMETYPE_VIDEO_VP8 -> "vp8"
        "video/av01" -> "av1"
        "video/dolby-vision" -> "dolby-vision"
        MediaFormat.MIMETYPE_VIDEO_MPEG4 -> "mpeg4"
        else -> m.removePrefix("video/")
    }

    private fun audioCodec(m: String) = when (m) {
        MediaFormat.MIMETYPE_AUDIO_AAC -> "aac"
        MediaFormat.MIMETYPE_AUDIO_AC3 -> "ac3"
        MediaFormat.MIMETYPE_AUDIO_EAC3 -> "eac3"
        MediaFormat.MIMETYPE_AUDIO_MPEG -> "mp3"
        MediaFormat.MIMETYPE_AUDIO_FLAC -> "flac"
        MediaFormat.MIMETYPE_AUDIO_OPUS -> "opus"
        MediaFormat.MIMETYPE_AUDIO_VORBIS -> "vorbis"
        else -> m.removePrefix("audio/")
    }

    /**
     * A typed, pasted or shared URL. Fetches at most 512 KiB of a page or manifest; never runs
     * scripts. When a web page is read, [onPageTitle] gets its `og:title` or `<title>` (recent
     * links, ADR 0014).
     */
    suspend fun fromLink(input: String, onPageTitle: (String) -> Unit = {}): Resolved = withContext(Dispatchers.IO) {
        val url = UrlResolver.extractUrl(input) ?: input.trim()
        var res = UrlResolver.fromUrl(url)
        if (res is Resolution.NeedsFetch) {
            res = try {
                val page = fetchPrefix(res.url)
                val mime = MimeTypes.normalize(page.contentType)
                if (page.textPrefix != null && (mime == null || mime == "text/html" || mime == "application/xhtml+xml")) {
                    UrlResolver.pageTitle(page.textPrefix)?.let(onPageTitle)
                }
                UrlResolver.fromResponse(page.finalUrl, page.contentType, page.textPrefix)
            } catch (e: IOException) {
                return@withContext Resolved.Refused(url, RefusalReason.UNREACHABLE_LINK, e.message)
            }
        }
        when (val r = res) {
            is Resolution.Playable -> prepare(r.draft)
            is Resolution.Found -> if (r.finds.size == 1) prepare(r.finds.single()) else Resolved.Choices(r.pageUrl, r.finds)
            is Resolution.NeedsBrowser -> Resolved.NeedsBrowser(r.pageUrl)
            is Resolution.ProtectedSite -> Resolved.ProtectedSite(r.site.name, r.url, r.message)
            is Resolution.NotPlayable -> Resolved.Refused(
                url,
                when (r.reason) {
                    Resolution.Reason.NOT_A_URL -> RefusalReason.NOT_A_LINK
                    Resolution.Reason.NO_MEDIA_ON_PAGE -> RefusalReason.NO_MEDIA_ON_PAGE
                    Resolution.Reason.PROTECTED -> RefusalReason.PROTECTED
                    Resolution.Reason.UNSUPPORTED_TYPE -> RefusalReason.UNSUPPORTED_FILE
                },
                r.message,
            )
            is Resolution.NeedsFetch -> Resolved.NeedsBrowser(url)
        }
    }

    /**
     * The last check before a web find is sent, run just before sending so signed URLs are
     * fresh: a manifest is read (with the stream's headers) to refuse DRM (feasibility R7).
     */
    suspend fun prepare(draft: MediaDraft): Resolved = withContext(Dispatchers.IO) {
        if (draft.format != Format.PROGRESSIVE) {
            val headers = StreamHeaders.allowed(draft.headers)
            val text = if (headers.isEmpty()) runCatching { fetchPrefix(draft.url).textPrefix }.getOrNull() else HttpProbe.text(draft.url, headers)
            if (text != null && ManifestInspector.isProtected(text)) {
                return@withContext Resolved.Refused(draft.title, RefusalReason.PROTECTED, UrlResolver.PROTECTED_MESSAGE)
            }
        }
        Resolved.Ok(draft.toMediaItem(newId("w-")), null)
    }

    /** First part of a manifest, for Find video's DRM and master/variant checks. */
    suspend fun manifestText(url: String, headers: Map<String, String>): String? = withContext(Dispatchers.IO) {
        HttpProbe.text(url, StreamHeaders.allowed(headers), max = MAX_PREFIX)
    }

    /**
     * Whether [item] plays only with its headers: one byte is asked for without them and with
     * them (ADR 0011: Cast's Default Media Receiver can't send headers, so a stream that
     * doesn't need them goes without).
     */
    suspend fun needsHeaders(item: MediaItem): Boolean = withContext(Dispatchers.IO) {
        if (item.headers.isEmpty()) return@withContext false
        val without = HttpProbe.status(item.url, mapOf("User-Agent" to USER_AGENT))
        val with = HttpProbe.status(item.url, item.headers)
        StreamHeaders.needsHeaders(without, with)
    }

    /** The Content-Type a media element's source answers with, for streams named without an extension. */
    suspend fun contentTypeOf(url: String, headers: Map<String, String>): String? = withContext(Dispatchers.IO) {
        try {
            val conn = HttpProbe.connect(url, StreamHeaders.allowed(headers), "bytes=0-0", 8_000)
            try { if (conn.responseCode in 200..299) conn.contentType else null } finally { conn.disconnect() }
        } catch (_: IOException) {
            null
        } catch (_: IllegalArgumentException) {
            null
        }
    }

    private class Prefix(val finalUrl: String, val contentType: String?, val textPrefix: String?)

    /** GET following up to 5 redirects (including http → https); reads text bodies only. */
    private fun fetchPrefix(start: String): Prefix {
        var url = start
        repeat(6) {
            val conn = URI(url).toURL().openConnection() as HttpURLConnection
            try {
                conn.instanceFollowRedirects = false
                conn.connectTimeout = 5_000
                conn.readTimeout = 8_000
                conn.setRequestProperty("User-Agent", USER_AGENT)
                conn.setRequestProperty("Accept", "text/html,application/xhtml+xml,application/vnd.apple.mpegurl,application/dash+xml,*/*;q=0.5")
                val code = conn.responseCode
                if (code in 300..399) {
                    val loc = conn.getHeaderField("Location") ?: throw IOException("Redirect without Location")
                    url = URI(url).resolve(loc).toString()
                    if (!UrlResolver.isHttpUrl(url)) throw IOException("Redirect to a non-web address")
                    return@repeat
                }
                if (code >= 400) throw IOException("The site answered $code")
                val type = conn.contentType
                val mime = MimeTypes.normalize(type)
                val textual = mime == null || mime.startsWith("text/") || mime == "application/xhtml+xml" || mime in MimeTypes.HLS || mime == MimeTypes.DASH
                val text = if (textual) {
                    val out = ByteArrayOutputStream()
                    conn.inputStream.use { input ->
                        val buf = ByteArray(8192)
                        while (out.size() < MAX_PREFIX) {
                            val n = input.read(buf, 0, minOf(buf.size, MAX_PREFIX - out.size()))
                            if (n < 0) break
                            out.write(buf, 0, n)
                        }
                    }
                    out.toString("UTF-8")
                } else null
                return Prefix(url, type, text)
            } finally {
                conn.disconnect()
            }
        }
        throw IOException("Too many redirects")
    }

    private companion object {
        const val MAX_PREFIX = 512 * 1024
        const val USER_AGENT = "Castle/0.1.0 (Android)"
    }
}
