package com.aidenlive.castle.core.media

import com.aidenlive.castle.core.crp.Capabilities
import com.aidenlive.castle.core.crp.Container
import com.aidenlive.castle.core.crp.Format
import com.aidenlive.castle.core.crp.Kind
import java.net.URI

/**
 * Orders finds the way people expect to be offered them (fixtures/pages/README.md, rule 6):
 * HLS, DASH, mp4/mov video, other video, audio; taller first; then page order.
 */
object MediaRanking {
    fun tier(d: MediaDraft): Int = when {
        d.kind == Kind.AUDIO -> 4
        d.format == Format.HLS -> 0
        d.format == Format.DASH -> 1
        d.container == Container.MP4 || d.container == Container.MOV -> 2
        else -> 3
    }

    /** [order] is each draft's first appearance (page offset or sighting order). Stable. */
    fun rank(drafts: List<Pair<MediaDraft, Int>>): List<MediaDraft> =
        drafts.sortedWith(
            compareBy<Pair<MediaDraft, Int>> { tier(it.first) }
                .thenByDescending { it.first.height ?: -1 }
                .thenBy { it.second },
        ).map { it.first }

    /** Moves the finds [caps] can play ahead of the rest, keeping their order otherwise. */
    fun preferSupported(drafts: List<MediaDraft>, caps: Capabilities?): List<MediaDraft> {
        if (caps == null) return drafts
        val (yes, no) = drafts.partition { supports(it, caps) }
        return yes + no
    }

    fun supports(d: MediaDraft, caps: Capabilities): Boolean =
        d.kind in caps.kinds && d.format in caps.formats &&
            (d.format != Format.PROGRESSIVE || d.container == null || d.container in caps.containers)

    private val HEIGHT_IN_NAME = Regex("(?<![0-9])(2160|1440|1080|720|576|540|480|360|288|240|144)p?(?![0-9])", RegexOption.IGNORE_CASE)
    private val HEIGHT_LABEL = Regex("^\\s*([0-9]{3,4})\\s*[pP]?\\s*$")

    /** A height from a label such as `720p` or `1080`. */
    fun heightFromLabel(label: String?): Int? =
        label?.let { HEIGHT_LABEL.find(it)?.groupValues?.get(1)?.toIntOrNull() }?.takeIf { it in 100..4320 }

    /** A standard height in the URL's last path segment (`clip_720p.mp4`, `/1080.mp4`). */
    fun heightFromUrl(url: String): Int? {
        val path = try { URI(url).rawPath } catch (_: Exception) { null } ?: url.substringBefore('?')
        val last = path.trimEnd('/').substringAfterLast('/')
        return HEIGHT_IN_NAME.find(last)?.groupValues?.get(1)?.toIntOrNull()
    }
}
