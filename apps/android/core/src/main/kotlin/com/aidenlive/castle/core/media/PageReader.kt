package com.aidenlive.castle.core.media

import com.aidenlive.castle.core.crp.Container
import com.aidenlive.castle.core.crp.Format
import com.aidenlive.castle.core.crp.Kind
import com.aidenlive.castle.core.json.CrpJson
import com.aidenlive.castle.core.json.JsonArray
import com.aidenlive.castle.core.json.JsonObject
import com.aidenlive.castle.core.json.JsonString
import com.aidenlive.castle.core.json.JsonValue
import java.net.URI

/** Decides whether a URL (with optional type and kind hints) is media, and what kind. */
object MediaClassifier {
    /** Extensions that are never a find on their own: segments, captions, images. */
    private val NOT_MEDIA_EXT = setOf("ts", "m2ts", "m4s", "cmfv", "cmfa", "vtt", "srt", "jpg", "jpeg", "png", "gif", "heic", "heif", "webp", "avif", "svg")

    /**
     * A draft for [url] (already absolute), or null when it isn't media. [typeHint] is a MIME
     * type from a `type` attribute or response; [audioHint] comes from `<audio>`, `AudioObject`.
     */
    fun classify(url: String, typeHint: String? = null, audioHint: Boolean = false, title: String = ""): MediaDraft? {
        if (!UrlResolver.isHttpUrl(url)) return null
        val t = title.ifBlank { UrlResolver.titleFromUrl(url) }
        val mime = MimeTypes.normalize(typeHint)?.takeIf { it.contains('/') }
        val kindFor = { k: Kind -> if (audioHint) Kind.AUDIO else k }
        if (mime != null) {
            when {
                mime in MimeTypes.HLS -> return MediaDraft(url, kindFor(if (mime.startsWith("audio/")) Kind.AUDIO else Kind.VIDEO), Format.HLS, null, "application/x-mpegURL", t)
                mime == MimeTypes.DASH -> return MediaDraft(url, kindFor(Kind.VIDEO), Format.DASH, null, MimeTypes.DASH, t)
            }
            val kc = MimeTypes.kindAndContainerForMime(mime)
            if (kc != null && kc.first != Kind.IMAGE && kc.second != Container.TS) {
                return MediaDraft(url, if (audioHint) Kind.AUDIO else kc.first, Format.PROGRESSIVE, kc.second, mime, t)
            }
            // A declared non-media type (text/html player pages, flash) is not a find.
            if (mime == "text/html" || mime == "application/xhtml+xml" || mime.startsWith("image/") || mime.startsWith("text/") ||
                mime == "application/x-shockwave-flash"
            ) return null
        }
        val ext = MimeTypes.extensionOf(pathOf(url))
        return when {
            ext == null || ext in NOT_MEDIA_EXT -> null
            ext == "m3u8" -> MediaDraft(url, kindFor(Kind.VIDEO), Format.HLS, null, "application/x-mpegURL", t)
            ext == "mpd" -> MediaDraft(url, kindFor(Kind.VIDEO), Format.DASH, null, MimeTypes.DASH, t)
            else -> MimeTypes.kindAndContainerForExtension(ext)?.takeIf { it.first != Kind.IMAGE }?.let { (k, c) ->
                MediaDraft(url, if (audioHint) Kind.AUDIO else k, Format.PROGRESSIVE, c, null, t)
            }
        }
    }

    internal fun pathOf(url: String): String = try { URI(url).rawPath ?: "" } catch (_: Exception) { url.substringBefore('?') }

    /** The URL without its `#fragment`: the key finds are deduplicated on. */
    fun withoutFragment(url: String): String = url.substringBefore('#')
}

/**
 * Step 2 of ADR 0011: reads a page's markup without running it (fixtures/pages/README.md, rule 2).
 * Regular expressions over the text; no DOM, no scripts, no network.
 */
object PageReader {
    /** One find before ranking: [offset] is where it first appears in the page text. */
    data class Find(val draft: MediaDraft, val offset: Int)

    private val COMMENT = Regex("<!--[\\s\\S]*?-->")
    private const val ATTRS = "((?:[^>\"']|\"[^\"]*\"|'[^']*')*)"
    private val SCRIPT = Regex("<script\\b$ATTRS>([\\s\\S]*?)</script\\s*>", RegexOption.IGNORE_CASE)
    private val TAG = Regex("<(/?)([a-zA-Z][a-zA-Z0-9-]*)$ATTRS>")
    private val ATTR = Regex("([^\\s\"'>/=]+)(?:\\s*=\\s*(\"([^\"]*)\"|'([^']*)'|([^\\s\"'>]+)))?")

    private val MEDIA_TYPES = Regex("^(VideoObject|AudioObject|MediaObject)$")

    /** Every media find in [html], deduplicated and ranked. [pageUrl] resolves relative links. */
    fun read(pageUrl: String, html: String, title: String = ""): List<MediaDraft> {
        val raw = ArrayList<Find>()
        val text = COMMENT.replace(html) { " ".repeat(it.value.length) }

        // Script bodies are read as data, then blanked so their text is never taken for tags.
        val scripts = SCRIPT.findAll(text).toList()
        val blanked = StringBuilder(text)
        for (m in scripts) {
            val body = m.groups[2]!!
            for (i in body.range) blanked.setCharAt(i, ' ')
        }
        val markup = blanked.toString()

        var base: String = pageUrl
        var baseSet = false
        val context = ArrayList<String>() // open video/audio/picture elements
        fun resolve(ref: String): String? = resolveUrl(base, ref)
        fun add(ref: String?, offset: Int, type: String? = null, audio: Boolean = false, height: Int? = null) {
            val r = ref?.trim()?.takeIf { it.isNotEmpty() } ?: return
            val abs = resolve(r) ?: return
            val d = MediaClassifier.classify(MediaClassifier.withoutFragment(abs), type, audio, title) ?: return
            raw += Find(d.copy(height = height ?: MediaRanking.heightFromUrl(d.url)), offset)
        }

        // Metas are grouped as they come (og:video, then its :secure_url and :type).
        class OgGroup(val offset: Int, val audio: Boolean) { var url: String? = null; var secure: String? = null; var type: String? = null }
        val og = ArrayList<OgGroup>()
        var twitterStream: Pair<String, Int>? = null
        var twitterType: String? = null

        for (m in TAG.findAll(markup)) {
            val closing = m.groupValues[1] == "/"
            val name = m.groupValues[2].lowercase()
            if (closing) {
                if (name == "video" || name == "audio" || name == "picture") {
                    val i = context.lastIndexOf(name)
                    if (i >= 0) while (context.size > i) context.removeAt(context.size - 1)
                }
                continue
            }
            val attrs = attributes(m.groupValues[3])
            val at = m.range.first
            when (name) {
                "base" -> if (!baseSet) attrs["href"]?.let { h -> resolveUrl(pageUrl, h)?.let { base = it; baseSet = true } }
                "video", "audio" -> {
                    add(attrs["src"] ?: attrs["data-src"], at, attrs["type"], audio = name == "audio")
                    if (!m.value.endsWith("/>")) context += name
                }
                "picture" -> if (!m.value.endsWith("/>")) context += name
                "source" -> {
                    val parent = context.lastOrNull()
                    if (parent == "video" || parent == "audio") {
                        val h = listOf("res", "size", "height", "data-res", "data-quality", "label").firstNotNullOfOrNull { MediaRanking.heightFromLabel(attrs[it]) }
                        add(attrs["src"] ?: attrs["data-src"], at, attrs["type"], audio = parent == "audio", height = h)
                    }
                }
                "link" -> {
                    val rel = attrs["rel"]?.lowercase()?.split(Regex("\\s+")).orEmpty()
                    val type = MimeTypes.normalize(attrs["type"])
                    if ("alternate" in rel && type != null && (type in MimeTypes.HLS || type == MimeTypes.DASH)) add(attrs["href"], at, type)
                }
                "meta" -> {
                    val key = (attrs["property"] ?: attrs["name"])?.lowercase()?.trim()
                    val content = attrs["content"]?.trim()
                    if (key != null && content != null) {
                        when (key) {
                            "og:video", "og:video:url" -> og += OgGroup(at, false).also { it.url = content }
                            "og:audio", "og:audio:url" -> og += OgGroup(at, true).also { it.url = content }
                            "og:video:secure_url", "og:audio:secure_url" -> {
                                val g = og.lastOrNull()?.takeIf { it.secure == null && it.audio == key.startsWith("og:audio") }
                                    ?: OgGroup(at, key.startsWith("og:audio")).also { og += it }
                                g.secure = content
                            }
                            "og:video:type", "og:audio:type" -> og.lastOrNull()?.let { if (it.type == null) it.type = content }
                            "twitter:player:stream" -> if (twitterStream == null) twitterStream = content to at
                            "twitter:player:stream:content_type" -> if (twitterType == null) twitterType = content
                        }
                    }
                }
            }
            // data-* attributes often hold a player's JSON config (Video.js data-setup).
            for ((k, v) in attrs) if (k.startsWith("data-") && v.contains(':')) {
                for (u in InlineScanner.scan(v)) add(u, at)
            }
        }
        for (g in og) {
            val type = MimeTypes.normalize(g.type)
            if (type == "text/html" || type == "application/x-shockwave-flash") continue
            add(g.secure ?: g.url, g.offset, g.type, audio = g.audio)
        }
        twitterStream?.let { (u, at) -> add(u, at, twitterType) }

        for (m in scripts) {
            val attrs = attributes(m.groupValues[1])
            val body = m.groups[2]!!
            val type = MimeTypes.normalize(attrs["type"])
            if (type == "application/ld+json") {
                readJsonLd(body.value) { url, audio -> add(url, body.range.first, audio = audio) }
            } else {
                for (u in InlineScanner.scan(body.value)) add(u, body.range.first)
            }
        }
        return dedupeAndRank(raw)
    }

    /** One entry per URL (first appearance wins, a known height is kept), then [MediaRanking.rank]. */
    fun dedupeAndRank(finds: List<Find>): List<MediaDraft> {
        val byUrl = LinkedHashMap<String, Find>()
        for (f in finds.sortedBy { it.offset }) {
            val prev = byUrl[f.draft.url]
            if (prev == null) {
                byUrl[f.draft.url] = f
            } else if (prev.draft.height == null && f.draft.height != null) {
                byUrl[f.draft.url] = prev.copy(draft = prev.draft.copy(height = f.draft.height))
            }
        }
        return MediaRanking.rank(byUrl.values.map { it.draft to it.offset })
    }

    private fun readJsonLd(text: String, emit: (String, Boolean) -> Unit) {
        val root = try { CrpJson.parse(text.trim()) } catch (_: Exception) { null }
        if (root == null) {
            // Not strict JSON (comments, trailing commas, duplicate keys): fall back to keys.
            for (u in InlineScanner.scan(text)) emit(u, false)
            return
        }
        fun strings(v: JsonValue?): List<String> = when (v) {
            is JsonString -> listOf(v.value)
            is JsonArray -> v.items.filterIsInstance<JsonString>().map { it.value }
            else -> emptyList()
        }
        fun walk(v: JsonValue, depth: Int) {
            if (depth > 32) return
            when (v) {
                is JsonArray -> v.items.forEach { walk(it, depth + 1) }
                is JsonObject -> {
                    val types = strings(v["@type"])
                    if (types.any { MEDIA_TYPES.matches(it) }) {
                        val audio = "AudioObject" in types
                        strings(v["contentUrl"]).forEach { emit(it, audio) }
                        // embedUrl is usually a player page; classify() drops it unless it is media.
                        strings(v["embedUrl"]).forEach { emit(it, audio) }
                    }
                    for (child in v.fields.values) walk(child, depth + 1)
                }
                else -> Unit
            }
        }
        walk(root, 0)
    }

    internal fun attributes(s: String): Map<String, String> {
        val out = LinkedHashMap<String, String>()
        for (a in ATTR.findAll(s)) {
            val k = a.groupValues[1].lowercase()
            if (k.isEmpty()) continue
            val v = a.groups[3]?.value ?: a.groups[4]?.value ?: a.groups[5]?.value ?: ""
            out.putIfAbsent(k, HtmlMeta.decodeEntities(v))
        }
        return out
    }

    internal fun resolveUrl(base: String, ref: String): String? {
        val r = ref.trim()
        if (r.isEmpty() || r.startsWith("blob:", true) || r.startsWith("data:", true) || r.startsWith("javascript:", true)) return null
        return try {
            val resolved = if (r.startsWith("//")) URI(base).scheme + ":" + r else URI(base).resolve(URI(encodeLoosely(r))).toString()
            resolved.takeIf { UrlResolver.isHttpUrl(it) }
        } catch (_: Exception) {
            null
        }
    }

    /** java.net.URI rejects spaces and a few characters browsers accept; escape just those. */
    private fun encodeLoosely(s: String): String = buildString {
        for (c in s) when (c) {
            ' ' -> append("%20")
            '|' -> append("%7C")
            '^' -> append("%5E")
            '`' -> append("%60")
            '{' -> append("%7B")
            '}' -> append("%7D")
            '<' -> append("%3C")
            '>' -> append("%3E")
            '"' -> append("%22")
            '\\' -> append("%5C")
            else -> append(c)
        }
    }
}

/**
 * Media URLs in inline script and JSON text: values of player-config keys and `loadSource("…")`
 * (fixtures/pages/README.md, rule 2). Returns decoded strings; the caller decides if they are media.
 */
object InlineScanner {
    private const val KEYS = "file|src|source|url|hls|hlsUrl|hls_url|dash|dashUrl|dash_url|manifest|manifestUrl|manifest_url|contentUrl|videoUrl|video_url|streamUrl|stream_url|mp4"
    private val DOUBLE = Regex("[\"']?\\b(?:$KEYS)[\"']?\\s*:\\s*\"((?:\\\\.|[^\"\\\\\\r\\n])*)\"", RegexOption.IGNORE_CASE)
    private val SINGLE = Regex("[\"']?\\b(?:$KEYS)[\"']?\\s*:\\s*'((?:\\\\.|[^'\\\\\\r\\n])*)'", RegexOption.IGNORE_CASE)
    private val LOAD_SOURCE = Regex("\\.loadSource\\(\\s*(?:\"((?:\\\\.|[^\"\\\\\\r\\n])*)\"|'((?:\\\\.|[^'\\\\\\r\\n])*)')")

    fun scan(text: String): List<String> {
        val hits = ArrayList<Pair<Int, String>>()
        for (re in listOf(DOUBLE, SINGLE)) for (m in re.findAll(text)) hits += m.range.first to m.groupValues[1]
        for (m in LOAD_SOURCE.findAll(text)) hits += m.range.first to (m.groups[1]?.value ?: m.groups[2]?.value ?: "")
        return hits.sortedBy { it.first }.map { unescape(it.second).trim() }.filter { it.isNotEmpty() }
    }

    /** JavaScript string escapes: `\/`, `\uXXXX`, `\xHH`, `\"`, `\'`, `\\`. */
    fun unescape(s: String): String {
        if ('\\' !in s) return s
        val sb = StringBuilder(s.length)
        var i = 0
        while (i < s.length) {
            val c = s[i]
            if (c != '\\' || i == s.length - 1) { sb.append(c); i++; continue }
            val n = s[i + 1]
            when {
                n == 'u' && i + 5 < s.length && s.substring(i + 2, i + 6).all { it.isHex() } -> {
                    sb.append(s.substring(i + 2, i + 6).toInt(16).toChar()); i += 6
                }
                n == 'x' && i + 3 < s.length && s.substring(i + 2, i + 4).all { it.isHex() } -> {
                    sb.append(s.substring(i + 2, i + 4).toInt(16).toChar()); i += 4
                }
                n == 'n' || n == 'r' || n == 't' -> { i += 2 }
                else -> { sb.append(n); i += 2 }
            }
        }
        return sb.toString()
    }

    private fun Char.isHex() = this in '0'..'9' || this in 'a'..'f' || this in 'A'..'F'
}
