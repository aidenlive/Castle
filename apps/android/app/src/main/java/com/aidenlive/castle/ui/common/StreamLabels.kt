package com.aidenlive.castle.ui.common

import com.aidenlive.castle.R
import com.aidenlive.castle.core.crp.Format
import com.aidenlive.castle.core.crp.Kind
import com.aidenlive.castle.core.media.CompatibilityCheck
import com.aidenlive.castle.core.media.MediaDraft
import java.net.URI

/** "Adaptive stream (HLS)", "MP4 video · 720p", "MP3 audio": how a found stream is named. */
fun streamLabel(d: MediaDraft): UiText = when {
    d.format == Format.HLS -> UiText.res(if (d.kind == Kind.AUDIO) R.string.stream_hls_audio else R.string.stream_hls)
    d.format == Format.DASH -> UiText.res(R.string.stream_dash)
    d.kind == Kind.AUDIO -> UiText.res(R.string.stream_audio, d.container?.let { CompatibilityCheck.containerName(it) } ?: "")
    d.height != null -> UiText.res(R.string.stream_video_height, d.container?.let { CompatibilityCheck.containerName(it) } ?: "", d.height!!)
    else -> UiText.res(R.string.stream_video, d.container?.let { CompatibilityCheck.containerName(it) } ?: "")
}

/** `cdn.example.com · clip.mp4`: where a stream comes from, short enough for one line. */
fun streamDetail(url: String): String = try {
    val u = URI(url)
    val name = (u.path ?: "").trimEnd('/').substringAfterLast('/')
    listOfNotNull(u.host, name.takeIf { it.isNotBlank() }?.take(60)).joinToString(" · ")
} catch (_: Exception) {
    url.take(80)
}
