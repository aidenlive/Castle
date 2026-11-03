package com.aidenlive.castle.core.media

import com.aidenlive.castle.core.crp.Container
import com.aidenlive.castle.core.crp.Format
import com.aidenlive.castle.core.crp.Kind
import com.aidenlive.castle.core.crp.MediaItem

/** MIME type ↔ CRP container/format mapping shared by every adapter. */
object MimeTypes {
    val HLS = setOf("application/vnd.apple.mpegurl", "application/x-mpegurl", "audio/mpegurl", "audio/x-mpegurl")
    const val DASH = "application/dash+xml"

    private val byMime: Map<String, Pair<Kind, Container>> = mapOf(
        "video/mp4" to (Kind.VIDEO to Container.MP4),
        "video/x-m4v" to (Kind.VIDEO to Container.MP4),
        "video/quicktime" to (Kind.VIDEO to Container.MOV),
        "video/x-matroska" to (Kind.VIDEO to Container.MKV),
        "video/webm" to (Kind.VIDEO to Container.WEBM),
        "video/mp2t" to (Kind.VIDEO to Container.TS),
        "video/vnd.dlna.mpeg-tts" to (Kind.VIDEO to Container.TS),
        "audio/mp4" to (Kind.AUDIO to Container.MP4),
        "audio/x-m4a" to (Kind.AUDIO to Container.MP4),
        "audio/mpeg" to (Kind.AUDIO to Container.MP3),
        "audio/mp3" to (Kind.AUDIO to Container.MP3),
        "audio/aac" to (Kind.AUDIO to Container.AAC),
        "audio/aacp" to (Kind.AUDIO to Container.AAC),
        "audio/flac" to (Kind.AUDIO to Container.FLAC),
        "audio/x-flac" to (Kind.AUDIO to Container.FLAC),
        "audio/wav" to (Kind.AUDIO to Container.WAV),
        "audio/x-wav" to (Kind.AUDIO to Container.WAV),
        "audio/wave" to (Kind.AUDIO to Container.WAV),
        "audio/webm" to (Kind.AUDIO to Container.WEBM),
        "image/jpeg" to (Kind.IMAGE to Container.JPEG),
        "image/png" to (Kind.IMAGE to Container.PNG),
        "image/gif" to (Kind.IMAGE to Container.GIF),
        "image/heic" to (Kind.IMAGE to Container.HEIC),
        "image/heif" to (Kind.IMAGE to Container.HEIC),
    )

    private val byExtension: Map<String, Pair<Kind, Container>> = mapOf(
        "mp4" to (Kind.VIDEO to Container.MP4), "m4v" to (Kind.VIDEO to Container.MP4),
        "mov" to (Kind.VIDEO to Container.MOV), "mkv" to (Kind.VIDEO to Container.MKV),
        "webm" to (Kind.VIDEO to Container.WEBM), "ts" to (Kind.VIDEO to Container.TS), "m2ts" to (Kind.VIDEO to Container.TS),
        "m4a" to (Kind.AUDIO to Container.MP4), "mp3" to (Kind.AUDIO to Container.MP3), "aac" to (Kind.AUDIO to Container.AAC),
        "flac" to (Kind.AUDIO to Container.FLAC), "wav" to (Kind.AUDIO to Container.WAV),
        "jpg" to (Kind.IMAGE to Container.JPEG), "jpeg" to (Kind.IMAGE to Container.JPEG), "png" to (Kind.IMAGE to Container.PNG),
        "gif" to (Kind.IMAGE to Container.GIF), "heic" to (Kind.IMAGE to Container.HEIC), "heif" to (Kind.IMAGE to Container.HEIC),
    )

    private val canonical: Map<Pair<Kind, Container>, String> = mapOf(
        (Kind.VIDEO to Container.MP4) to "video/mp4", (Kind.AUDIO to Container.MP4) to "audio/mp4",
        (Kind.VIDEO to Container.MOV) to "video/quicktime", (Kind.VIDEO to Container.MKV) to "video/x-matroska",
        (Kind.VIDEO to Container.WEBM) to "video/webm", (Kind.AUDIO to Container.WEBM) to "audio/webm",
        (Kind.VIDEO to Container.TS) to "video/mp2t", (Kind.AUDIO to Container.MP3) to "audio/mpeg",
        (Kind.AUDIO to Container.AAC) to "audio/aac", (Kind.AUDIO to Container.FLAC) to "audio/flac",
        (Kind.AUDIO to Container.WAV) to "audio/wav", (Kind.IMAGE to Container.JPEG) to "image/jpeg",
        (Kind.IMAGE to Container.PNG) to "image/png", (Kind.IMAGE to Container.GIF) to "image/gif",
        (Kind.IMAGE to Container.HEIC) to "image/heic",
    )

    fun normalize(mime: String?): String? = mime?.substringBefore(';')?.trim()?.lowercase()?.takeIf { it.isNotEmpty() }

    fun containerFor(mime: String?): Container? = normalize(mime)?.let { byMime[it]?.second }

    fun kindAndContainerForMime(mime: String?): Pair<Kind, Container>? = normalize(mime)?.let { byMime[it] }

    fun kindAndContainerForExtension(ext: String?): Pair<Kind, Container>? = ext?.lowercase()?.let { byExtension[it] }

    fun formatForMime(mime: String?): Format? = when (val m = normalize(mime)) {
        null -> null
        in HLS -> Format.HLS
        DASH -> Format.DASH
        else -> if (byMime.containsKey(m)) Format.PROGRESSIVE else null
    }

    /** The type to declare to a receiver: the item's own when given, otherwise a canonical one. */
    fun forItem(item: MediaItem): String = item.mimeType ?: when (item.format) {
        Format.HLS -> "application/x-mpegURL"
        Format.DASH -> DASH
        Format.PROGRESSIVE -> item.container?.let { canonical[item.kind to it] ?: canonical[Kind.VIDEO to it] } ?: "application/octet-stream"
    }

    fun extensionOf(pathOrName: String): String? {
        val last = pathOrName.substringBefore('?').substringBefore('#').substringAfterLast('/')
        val dot = last.lastIndexOf('.')
        return if (dot <= 0 || dot == last.length - 1) null else last.substring(dot + 1).lowercase()
    }
}
