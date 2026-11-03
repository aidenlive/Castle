package com.aidenlive.castle.core.media

import com.aidenlive.castle.core.crp.Container
import com.aidenlive.castle.core.crp.Format
import com.aidenlive.castle.core.crp.Kind
import com.aidenlive.castle.core.crp.MediaItem
import com.aidenlive.castle.core.crp.Origin
import java.net.URI

/** A playable web media URL, before it becomes a [MediaItem] with an id. */
data class MediaDraft(
    val url: String,
    val kind: Kind,
    val format: Format,
    val container: Container?,
    val mimeType: String?,
    val title: String,
    val artworkUrl: String? = null,
) {
    fun toMediaItem(id: String, origin: Origin = Origin.WEB) = MediaItem(
        id = id, url = url, kind = kind, format = format, container = container,
        mimeType = mimeType?.takeIf { it.length <= 127 }, title = title.take(200).ifBlank { "Video" },
        artworkUrl = artworkUrl?.takeIf { it.length <= 2048 }, origin = origin,
    )
}

sealed interface Resolution {
    data class Playable(val draft: MediaDraft) : Resolution

    /** Nothing in the URL says what it is: fetch it and call [UrlResolver.fromResponse]. */
    data class NeedsFetch(val url: String) : Resolution

    data class NotPlayable(val reason: Reason, val message: String) : Resolution

    enum class Reason { NOT_A_URL, NO_MEDIA_ON_PAGE, PROTECTED, UNSUPPORTED_TYPE }
}

/**
 * Turns a URL (typed, pasted, or shared) into something a receiver can play. It reads the
 * URL, the response Content-Type, and `og:video` metadata. It never runs page scripts and
 * never scrapes players (spec, Media sources).
 */
object UrlResolver {
    const val NO_MEDIA_MESSAGE = "Castle couldn't find a video file on this page. Play it in the site's own app and use its cast button."
    const val PROTECTED_MESSAGE = "This video is protected and can only play in its own app."

    private val URL_IN_TEXT = Regex("https?://[^\\s<>\"'`]+", RegexOption.IGNORE_CASE)

    /** The first http(s) URL in shared text such as "Watch this https://…". */
    fun extractUrl(text: String): String? {
        val m = URL_IN_TEXT.find(text) ?: return null
        return m.value.trimEnd('.', ',', ';', ':', '!', '?', ')', ']', '}').takeIf { isHttpUrl(it) }
    }

    fun isHttpUrl(s: String): Boolean = try {
        val u = URI(s)
        (u.scheme.equals("http", true) || u.scheme.equals("https", true)) && !u.host.isNullOrEmpty() && s.length <= 2048
    } catch (_: Exception) {
        false
    }

    /** Decide from the URL alone. */
    fun fromUrl(url: String): Resolution {
        if (!isHttpUrl(url)) return Resolution.NotPlayable(Resolution.Reason.NOT_A_URL, "That isn't a web address Castle can open.")
        val ext = MimeTypes.extensionOf(URI(url).rawPath ?: "")
        val title = titleFromUrl(url)
        return when (ext) {
            "m3u8" -> Resolution.Playable(MediaDraft(url, Kind.VIDEO, Format.HLS, null, "application/x-mpegURL", title))
            "mpd" -> Resolution.Playable(MediaDraft(url, Kind.VIDEO, Format.DASH, null, MimeTypes.DASH, title))
            else -> MimeTypes.kindAndContainerForExtension(ext)?.let { (kind, container) ->
                Resolution.Playable(MediaDraft(url, kind, Format.PROGRESSIVE, container, null, title))
            } ?: Resolution.NeedsFetch(url)
        }
    }

    /**
     * Decide from a fetched response. [finalUrl] is after redirects. [bodyPrefix] is the
     * first part of the body as text, needed for HTML pages and stream manifests.
     */
    fun fromResponse(finalUrl: String, contentType: String?, bodyPrefix: String?): Resolution {
        val mime = MimeTypes.normalize(contentType)
        val title = titleFromUrl(finalUrl)
        when {
            mime != null && mime in MimeTypes.HLS -> {
                if (bodyPrefix != null && ManifestInspector.hlsIsProtected(bodyPrefix)) return protected()
                return Resolution.Playable(MediaDraft(finalUrl, Kind.VIDEO, Format.HLS, null, contentType?.substringBefore(';')?.trim(), title))
            }
            mime == MimeTypes.DASH -> {
                if (bodyPrefix != null && ManifestInspector.dashIsProtected(bodyPrefix)) return protected()
                return Resolution.Playable(MediaDraft(finalUrl, Kind.VIDEO, Format.DASH, null, MimeTypes.DASH, title))
            }
            mime == "text/html" || mime == "application/xhtml+xml" -> {
                return if (bodyPrefix == null) Resolution.NotPlayable(Resolution.Reason.NO_MEDIA_ON_PAGE, NO_MEDIA_MESSAGE) else fromHtml(finalUrl, bodyPrefix)
            }
        }
        MimeTypes.kindAndContainerForMime(mime)?.let { (kind, container) ->
            return Resolution.Playable(MediaDraft(finalUrl, kind, Format.PROGRESSIVE, container, mime, title))
        }
        // A generic type (octet-stream, or none): fall back to the extension.
        val byUrl = fromUrl(finalUrl)
        if (byUrl is Resolution.Playable) return byUrl
        return Resolution.NotPlayable(Resolution.Reason.UNSUPPORTED_TYPE, "Castle can't cast this kind of file.")
    }

    /** Reads `og:video` (and its `:url`, `:secure_url`, `:type`) plus `og:title` and `og:image`. */
    fun fromHtml(pageUrl: String, html: String): Resolution {
        val metas = HtmlMeta.parse(html)
        val pageTitle = metas.firstOrNull { it.first == "og:title" }?.second
            ?: Regex("<title[^>]*>([^<]{1,300})</title>", RegexOption.IGNORE_CASE).find(html)?.groupValues?.get(1)?.let { HtmlMeta.decodeEntities(it).trim() }
        val image = metas.firstOrNull { it.first == "og:image" || it.first == "og:image:secure_url" }?.second?.let { resolveAgainst(pageUrl, it) }

        data class Candidate(var url: String? = null, var secureUrl: String? = null, var type: String? = null)
        val candidates = ArrayList<Candidate>()
        for ((key, value) in metas) {
            when (key) {
                "og:video", "og:video:url" -> candidates += Candidate(url = value)
                "og:video:secure_url" -> (candidates.lastOrNull()?.takeIf { it.secureUrl == null } ?: Candidate().also { candidates += it }).secureUrl = value
                "og:video:type" -> candidates.lastOrNull()?.let { if (it.type == null) it.type = value }
            }
        }
        for (c in candidates) {
            val raw = c.secureUrl ?: c.url ?: continue
            val url = resolveAgainst(pageUrl, raw) ?: continue
            val type = MimeTypes.normalize(c.type)
            // Embedded players (text/html, flash) are pages, not media files.
            if (type == "text/html" || type == "application/x-shockwave-flash") continue
            val res = if (type != null && (MimeTypes.formatForMime(type) != null)) fromResponse(url, type, null) else fromUrl(url)
            if (res is Resolution.Playable) {
                return Resolution.Playable(res.draft.copy(title = pageTitle?.takeIf { it.isNotBlank() } ?: res.draft.title, artworkUrl = image))
            }
        }
        return Resolution.NotPlayable(Resolution.Reason.NO_MEDIA_ON_PAGE, NO_MEDIA_MESSAGE)
    }

    private fun protected() = Resolution.NotPlayable(Resolution.Reason.PROTECTED, PROTECTED_MESSAGE)

    private fun resolveAgainst(base: String, ref: String): String? = try {
        val r = URI(base).resolve(ref.trim()).toString()
        r.takeIf { isHttpUrl(it) }
    } catch (_: Exception) {
        null
    }

    fun titleFromUrl(url: String): String = try {
        val u = URI(url)
        val last = (u.path ?: "").trimEnd('/').substringAfterLast('/')
        last.ifBlank { u.host ?: "Video" }
    } catch (_: Exception) {
        "Video"
    }
}

/** Minimal `<meta>` reader. Regular expressions over the markup; no DOM, no scripts. */
internal object HtmlMeta {
    private val META = Regex("<meta\\b[^>]*>", RegexOption.IGNORE_CASE)
    private val ATTR = Regex("([a-zA-Z_:.-]+)\\s*=\\s*(\"([^\"]*)\"|'([^']*)'|([^\\s\"'>]+))")

    /** (property-or-name lower-cased, decoded content) in document order. */
    fun parse(html: String): List<Pair<String, String>> = META.findAll(html).mapNotNull { m ->
        val attrs = HashMap<String, String>()
        for (a in ATTR.findAll(m.value)) {
            val v = a.groups[3]?.value ?: a.groups[4]?.value ?: a.groups[5]?.value ?: ""
            attrs.putIfAbsent(a.groupValues[1].lowercase(), v)
        }
        val key = (attrs["property"] ?: attrs["name"])?.lowercase()?.trim() ?: return@mapNotNull null
        val content = attrs["content"] ?: return@mapNotNull null
        key to decodeEntities(content).trim()
    }.toList()

    fun decodeEntities(s: String): String = Regex("&(#x[0-9a-fA-F]+|#[0-9]+|amp|lt|gt|quot|apos|#39);").replace(s) { m ->
        when (val e = m.groupValues[1]) {
            "amp" -> "&"
            "lt" -> "<"
            "gt" -> ">"
            "quot" -> "\""
            "apos", "#39" -> "'"
            else -> {
                val cp = if (e.startsWith("#x")) e.substring(2).toIntOrNull(16) else e.substring(1).toIntOrNull()
                if (cp != null && Character.isValidCodePoint(cp)) String(Character.toChars(cp)) else m.value
            }
        }
    }
}

/** Detects DRM in stream manifests so Castle refuses protected media (feasibility R7). */
object ManifestInspector {
    private val DRM_KEYFORMATS = listOf(
        "com.apple.streamingkeydelivery", // FairPlay
        "urn:uuid:edef8ba9-79d6-4ace-a3c8-27dcd51d21ed", // Widevine
        "urn:uuid:9a04f079-9840-4286-ab92-e65be0885f95", // PlayReady
        "com.microsoft.playready",
    )

    fun hlsIsProtected(text: String): Boolean = text.lineSequence().any { line ->
        val l = line.trim()
        (l.startsWith("#EXT-X-KEY:") || l.startsWith("#EXT-X-SESSION-KEY:")) && run {
            val method = Regex("METHOD=([A-Z0-9-]+)").find(l)?.groupValues?.get(1)
            val keyFormat = Regex("KEYFORMAT=\"([^\"]*)\"").find(l)?.groupValues?.get(1)?.lowercase()
            method == "SAMPLE-AES" || method == "SAMPLE-AES-CTR" || (keyFormat != null && DRM_KEYFORMATS.any { keyFormat.contains(it) })
        }
    }

    fun dashIsProtected(text: String): Boolean = Regex("<(\\w+:)?ContentProtection\\b").containsMatchIn(text)
}
