package com.aidenlive.castle.core.media

import com.aidenlive.castle.core.crp.Format
import com.aidenlive.castle.core.crp.Kind
import java.net.URI

/**
 * Step 3 of ADR 0011 (Find video): classifies one request the in-app browser made, or one
 * `currentSrc` a media element reported, into a candidate stream. It never blocks or alters
 * the request; the app only observes.
 *
 * - Segments (`.ts`, `.m4s`, CMAF chunks, `init.mp4`, `/segment/…`) are not streams.
 * - Byte-range chunks (`range=` / `bytestart=` query, `/range/a-b` paths, a bounded `Range`
 *   that starts past 0) are not streams; a bounded range from 0 is kept but marked [partial].
 * - Ads and trackers (known ad hosts, `/ads/`, VAST/VMAP) are not streams.
 */
object StreamSniffer {
    sealed interface Result {
        /** A stream to list. [partial] when it was fetched as a bounded byte range from 0. */
        data class Stream(val draft: MediaDraft, val partial: Boolean = false) : Result

        /** A media element plays it but nothing names the type: probe Content-Type, then classify again. */
        data class NeedsType(val url: String) : Result

        data class Ignored(val reason: Reason) : Result
    }

    enum class Reason { NOT_HTTP, AD_OR_TRACKER, SEGMENT, BYTE_RANGE_CHUNK, NOT_MEDIA }

    private val AD_HOSTS = listOf(
        "doubleclick.net", "googlesyndication.com", "googleadservices.com", "imasdk.googleapis.com", "2mdn.net",
        "amazon-adsystem.com", "adnxs.com", "moatads.com", "scorecardresearch.com", "springserve.com", "spotxchange.com",
        "spotx.tv", "adsrvr.org", "teads.tv", "innovid.com", "serving-sys.com", "flashtalking.com", "adform.net",
        "pubmatic.com", "rubiconproject.com", "fwmrm.net", "tremorhub.com", "yieldmo.com", "outbrain.com", "taboola.com",
        "criteo.com", "openx.net", "smartadserver.com", "adition.com", "vidoomy.com", "connatix.com", "primis.tech",
        "google-analytics.com", "googletagmanager.com", "omtrdc.net", "demdex.net", "chartbeat.net", "mux.com/data",
        "litix.io", "conviva.com", "nr-data.net", "brightcove.net/metrics",
    )
    private val AD_PATH_SEGMENTS = setOf("ad", "ads", "adserver", "advert", "adverts", "advertising", "preroll", "midroll", "postroll", "vast", "vmap", "beacon", "pixel", "tracking")
    private val AD_PATH_TOKENS = Regex("/(vast|vmap)(/|\\.xml$|$)", RegexOption.IGNORE_CASE)

    private val SEGMENT_EXT = setOf("ts", "m4s", "cmfv", "cmfa", "cmft", "m4f", "vtt", "webvtt", "key")
    private val SEGMENT_NAME = Regex(
        "^(init|seg|segment|chunk|frag|fragment)([-_.]?[0-9]+|[-_.][0-9a-z]+)?\\.(mp4|m4a|m4v|aac|mp3|webm)$|[-_](init|seg|segment|chunk|frag)[-_]?[0-9]*\\.(mp4|m4a|m4v|aac|mp3|webm)$",
        RegexOption.IGNORE_CASE,
    )
    private val SEGMENT_DIRS = setOf("segment", "segments", "chunk", "chunks", "frag", "fragments")
    private val RANGE_QUERY = Regex("(?i)(^|[&;])(range|bytestart|byteend|byterange|bytes)=")
    private val RANGE_PATH = Regex("/range/[0-9]+-[0-9]+(/|$)")
    private val RANGE_HEADER = Regex("(?i)^\\s*bytes\\s*=\\s*([0-9]+)\\s*-\\s*([0-9]*)\\s*$")

    fun classify(
        url: String,
        contentType: String? = null,
        requestHeaders: Map<String, String> = emptyMap(),
        /** True for a `currentSrc`/`src` a `<video>` or `<audio>` reported: it is media whatever its name. */
        fromMediaElement: Boolean = false,
        audioElement: Boolean = false,
    ): Result {
        if (!UrlResolver.isHttpUrl(url)) return Result.Ignored(Reason.NOT_HTTP)
        val u = try { URI(url) } catch (_: Exception) { return Result.Ignored(Reason.NOT_HTTP) }
        val clean = MediaClassifier.withoutFragment(url)
        if (isAdOrTracker(u)) return Result.Ignored(Reason.AD_OR_TRACKER)

        val path = u.rawPath.orEmpty()
        val last = path.substringAfterLast('/')
        val ext = MimeTypes.extensionOf(path)
        if (ext in SEGMENT_EXT || SEGMENT_NAME.containsMatchIn(last) || path.split('/').dropLast(1).any { it.lowercase() in SEGMENT_DIRS }) {
            return Result.Ignored(Reason.SEGMENT)
        }
        if (RANGE_QUERY.containsMatchIn(u.rawQuery.orEmpty()) || RANGE_PATH.containsMatchIn(path)) return Result.Ignored(Reason.BYTE_RANGE_CHUNK)
        var partial = false
        requestHeaders.entries.firstOrNull { it.key.equals("Range", ignoreCase = true) }?.value?.let { r ->
            RANGE_HEADER.find(r)?.let { m ->
                val start = m.groupValues[1].toLongOrNull() ?: 0
                val bounded = m.groupValues[2].isNotEmpty()
                if (bounded && start > 0) return Result.Ignored(Reason.BYTE_RANGE_CHUNK)
                if (bounded) partial = true
            }
        }

        val mime = MimeTypes.normalize(contentType)
        if (mime == "video/mp2t" || mime == "video/vnd.dlna.mpeg-tts") return Result.Ignored(Reason.SEGMENT)
        val draft = MediaClassifier.classify(clean, mime?.takeIf { it != "application/octet-stream" && it != "binary/octet-stream" }, audioElement)
            ?: byToken(clean, u, audioElement)
        if (draft != null) return Result.Stream(draft.copy(height = MediaRanking.heightFromUrl(clean)), partial)
        if (fromMediaElement && (mime == null || mime.endsWith("octet-stream"))) return Result.NeedsType(clean)
        return Result.Ignored(Reason.NOT_MEDIA)
    }

    /** Manifest URLs without an extension: `…(format=m3u8-aapl)`, `?format=mpd`. */
    private fun byToken(url: String, u: URI, audio: Boolean): MediaDraft? {
        val s = (u.rawPath.orEmpty() + "?" + u.rawQuery.orEmpty()).lowercase()
        val kind = if (audio) Kind.AUDIO else Kind.VIDEO
        return when {
            Regex("[=(.]m3u8").containsMatchIn(s) -> MediaDraft(url, kind, Format.HLS, null, "application/x-mpegURL", UrlResolver.titleFromUrl(url))
            Regex("[=(.](mpd|dash)([-)&]|$)").containsMatchIn(s) && "format=" in s -> MediaDraft(url, kind, Format.DASH, null, MimeTypes.DASH, UrlResolver.titleFromUrl(url))
            else -> null
        }
    }

    fun isAdOrTracker(u: URI): Boolean {
        val host = u.host?.lowercase() ?: return false
        val hostPath = host + u.rawPath.orEmpty().lowercase()
        for (a in AD_HOSTS) {
            val domain = a.substringBefore('/')
            val pathPrefix = a.substringAfter('/', "")
            val hostMatches = host == domain || host.endsWith(".$domain")
            if (hostMatches && (pathPrefix.isEmpty() || hostPath.startsWith("$host/$pathPrefix"))) return true
        }
        val dirs = u.rawPath.orEmpty().lowercase().split('/').filter { it.isNotEmpty() }
        if (dirs.dropLast(1).any { it in AD_PATH_SEGMENTS }) return true
        if (AD_PATH_TOKENS.containsMatchIn(u.rawPath.orEmpty())) return true
        return false
    }
}

/** Master/variant structure of an HLS playlist, from its text. */
object HlsPlaylist {
    fun isMaster(text: String): Boolean = text.lineSequence().any { it.trim().startsWith("#EXT-X-STREAM-INF") }

    /** Absolute URLs of the variant and rendition playlists a master lists. */
    fun children(playlistUrl: String, text: String): List<String> {
        val out = ArrayList<String>()
        var expectUri = false
        for (raw in text.lineSequence()) {
            val line = raw.trim()
            when {
                line.isEmpty() -> Unit
                line.startsWith("#EXT-X-STREAM-INF") -> expectUri = true
                line.startsWith("#EXT-X-MEDIA:") || line.startsWith("#EXT-X-I-FRAME-STREAM-INF") ->
                    Regex("URI=\"([^\"]+)\"").find(line)?.groupValues?.get(1)?.let { r -> PageReader.resolveUrl(playlistUrl, r)?.let { out += it } }
                line.startsWith("#") -> Unit
                expectUri -> {
                    PageReader.resolveUrl(playlistUrl, line)?.let { out += MediaClassifier.withoutFragment(it) }
                    expectUri = false
                }
            }
        }
        return out
    }
}

/**
 * The live list of streams one Find video page has shown (ADR 0011 step 3). Thread-safe:
 * the WebView reports from its IO thread and the JS bridge thread.
 *
 * Shown: every stream, deduplicated by URL, ranked like page finds. Hidden: playlists a seen
 * master lists (variants and renditions), HLS media playlists once any master is known,
 * byte-range-fetched files once a manifest is known, and anything DRM-protected.
 */
class SniffedStreams(private val maxEntries: Int = 64) {
    private class Entry(var draft: MediaDraft, val order: Int, var partial: Boolean) {
        var listedBy: String? = null
        var master: Boolean? = null
        var drm = false
    }

    private val entries = LinkedHashMap<String, Entry>()
    private val children = HashMap<String, String>() // child URL -> master URL
    private var counter = 0

    /** True once the page asked for a DRM key system (EME) or a manifest signalled DRM. */
    @get:Synchronized
    var pageUsesDrm = false
        private set

    /** True once a media element played from a `blob:` URL (MSE): streams come from requests. */
    @get:Synchronized
    var pageUsesMse = false
        private set

    /** Adds [draft]; returns true when the shown list may have changed. */
    @Synchronized
    fun add(draft: MediaDraft, partial: Boolean = false): Boolean {
        val key = MediaClassifier.withoutFragment(draft.url)
        val existing = entries[key]
        if (existing != null) {
            var changed = false
            if (existing.partial && !partial) { existing.partial = false; changed = true }
            if (existing.draft.headers.isEmpty() && draft.headers.isNotEmpty()) { existing.draft = existing.draft.copy(headers = draft.headers); changed = true }
            return changed
        }
        if (entries.size >= maxEntries) return false
        val e = Entry(draft.copy(url = key), counter++, partial)
        children[key]?.let { e.listedBy = it; if (entries[it]?.drm == true) e.drm = true }
        entries[key] = e
        return true
    }

    /** The first part of a manifest the app fetched for a shown stream: DRM, master and children. */
    @Synchronized
    fun onManifest(url: String, text: String): Boolean {
        val key = MediaClassifier.withoutFragment(url)
        val e = entries[key] ?: return false
        val drm = ManifestInspector.isProtected(text)
        if (drm) { e.drm = true; pageUsesDrm = true }
        if (text.trimStart().startsWith("#EXTM3U")) {
            val isMaster = HlsPlaylist.isMaster(text)
            e.master = isMaster
            if (isMaster) {
                for (c in HlsPlaylist.children(key, text)) {
                    children[c] = key
                    entries[c]?.let { child -> child.listedBy = key; if (drm) child.drm = true }
                }
            }
        }
        return true
    }

    @Synchronized
    fun markDrm() { pageUsesDrm = true }

    @Synchronized
    fun markMse() { pageUsesMse = true }

    @Synchronized
    fun isDrm(url: String): Boolean = entries[MediaClassifier.withoutFragment(url)]?.drm == true

    @Synchronized
    fun find(url: String): MediaDraft? = entries[MediaClassifier.withoutFragment(url)]?.draft

    /** Streams to offer, best first. */
    @Synchronized
    fun shown(): List<MediaDraft> {
        val all = entries.values.toList()
        val anyMaster = all.any { it.master == true && !it.drm }
        val anyManifest = all.any { (it.draft.format == Format.HLS || it.draft.format == Format.DASH) && !it.drm }
        val keep = all.filter { e ->
            !e.drm && e.listedBy == null &&
                !(anyMaster && e.draft.format == Format.HLS && e.master == false) &&
                !(anyManifest && e.partial)
        }
        return MediaRanking.rank(keep.map { it.draft to it.order })
    }

    @Synchronized
    fun clear() {
        entries.clear()
        children.clear()
        pageUsesDrm = false
        pageUsesMse = false
    }
}
