package com.aidenlive.castle.core.media

import com.aidenlive.castle.core.crp.Capabilities
import com.aidenlive.castle.core.crp.Container
import com.aidenlive.castle.core.crp.Format
import com.aidenlive.castle.core.crp.Kind
import com.aidenlive.castle.core.crp.MediaItem

/**
 * What the sender learned about a local file's streams (Android: MediaExtractor). All fields
 * optional: web URLs usually have none, and the check then relies on container and format.
 */
data class MediaProbe(
    /** Lower-case CRP codec names: h264, hevc, vp9, av1, aac, ac3, eac3, mp3, flac, opus… */
    val videoCodec: String? = null,
    val audioCodec: String? = null,
    val videoHeight: Int? = null,
    val videoBitDepth: Int? = null,
    val drmProtected: Boolean = false,
)

/** One reason an item cannot play on a receiver, with a sentence fit to show a person (spec F3). */
data class Incompatibility(val reason: Reason, val message: String) {
    enum class Reason { KIND, FORMAT, CONTAINER, VIDEO_CODEC, AUDIO_CODEC, RESOLUTION, HEADERS, DRM, SUBTITLES }

    /** Subtitles that cannot show do not stop the item playing. */
    val blocking: Boolean get() = reason != Reason.SUBTITLES
}

sealed interface Compatibility {
    data object Compatible : Compatibility
    data class Warn(val notes: List<Incompatibility>) : Compatibility
    data class Incompatible(val reasons: List<Incompatibility>) : Compatibility {
        val primary: Incompatibility get() = reasons.first()
    }
}

object CompatibilityCheck {
    fun check(item: MediaItem, caps: Capabilities, probe: MediaProbe? = null): Compatibility {
        val out = ArrayList<Incompatibility>()
        if (probe?.drmProtected == true) {
            out += Incompatibility(Incompatibility.Reason.DRM, "This video is protected and can only play in its own app.")
        }
        if (item.kind !in caps.kinds) out += Incompatibility(Incompatibility.Reason.KIND, "This TV can't ${kindVerb(item.kind)}.")
        if (item.format !in caps.formats) out += Incompatibility(Incompatibility.Reason.FORMAT, "This TV can't play ${formatName(item.format)}.")
        val container = item.container
        if (item.format == Format.PROGRESSIVE && container != null && container !in caps.containers) {
            out += Incompatibility(Incompatibility.Reason.CONTAINER, "This TV can't play ${containerName(container)} files.")
        }
        if (item.headers.isNotEmpty() && caps.requestHeaders != true) {
            out += Incompatibility(Incompatibility.Reason.HEADERS, "This TV can't send the sign-in details this video needs.")
        }
        if (probe != null) {
            val vc = probe.videoCodec
            val codecs = caps.videoCodecs
            if (vc != null && codecs != null && vc !in codecs) {
                val depth = probe.videoBitDepth?.takeIf { it > 8 }?.let { " $it-bit" } ?: ""
                out += Incompatibility(Incompatibility.Reason.VIDEO_CODEC, "This TV can't play ${codecName(vc)}$depth.")
            }
            val ac = probe.audioCodec
            val aCodecs = caps.audioCodecs
            if (ac != null && aCodecs != null && ac !in aCodecs) {
                out += Incompatibility(Incompatibility.Reason.AUDIO_CODEC, "This TV can't play ${codecName(ac)} audio.")
            }
            val h = probe.videoHeight
            val max = caps.maxVideoHeight
            if (h != null && max != null && max > 0 && h > max) {
                out += Incompatibility(Incompatibility.Reason.RESOLUTION, "This TV can't show video taller than ${max}p; this one is ${h}p.")
            }
        }
        val tf = caps.textTrackFormats
        val unsupportedTracks = item.textTracks.filter { tf == null || it.format !in tf }
        if (unsupportedTracks.isNotEmpty()) {
            out += Incompatibility(Incompatibility.Reason.SUBTITLES, "Subtitles for this item won't show on this TV.")
        }
        val blocking = out.filter { it.blocking }
        return when {
            blocking.isNotEmpty() -> Compatibility.Incompatible(blocking + out.filterNot { it.blocking })
            out.isNotEmpty() -> Compatibility.Warn(out)
            else -> Compatibility.Compatible
        }
    }

    private fun kindVerb(k: Kind) = when (k) {
        Kind.VIDEO -> "play video"
        Kind.AUDIO -> "play audio"
        Kind.IMAGE -> "show photos"
    }

    fun formatName(f: Format) = when (f) {
        Format.HLS -> "HLS streams"
        Format.DASH -> "DASH streams"
        Format.PROGRESSIVE -> "direct video files"
    }

    fun containerName(c: Container) = when (c) {
        Container.JPEG -> "JPEG"
        Container.HEIC -> "HEIC"
        else -> c.wire.uppercase()
    }

    fun codecName(c: String) = when (c.lowercase()) {
        "h264", "avc" -> "H.264"
        "hevc", "h265" -> "HEVC"
        "vp9" -> "VP9"
        "vp8" -> "VP8"
        "av1" -> "AV1"
        "aac" -> "AAC"
        "ac3" -> "Dolby Digital"
        "eac3" -> "Dolby Digital Plus"
        "mp3" -> "MP3"
        "flac" -> "FLAC"
        "opus" -> "Opus"
        "vorbis" -> "Vorbis"
        "dts" -> "DTS"
        else -> c.uppercase()
    }
}
