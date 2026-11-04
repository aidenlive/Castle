package com.aidenlive.castle.ui.nowplaying

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.aidenlive.castle.R
import com.aidenlive.castle.core.crp.PlaybackState
import com.aidenlive.castle.data.adapters.LinkState
import com.aidenlive.castle.data.settings.Look
import com.aidenlive.castle.ui.common.formatTime
import com.aidenlive.castle.ui.common.resolve
import com.aidenlive.castle.ui.common.spokenTime
import com.aidenlive.castle.ui.components.ButtonKind
import com.aidenlive.castle.ui.components.CastleButton
import com.aidenlive.castle.ui.components.CastleNotice
import com.aidenlive.castle.ui.components.NoticeTone
import com.aidenlive.castle.ui.components.ScrubBar
import com.aidenlive.castle.ui.components.ScrubStyle
import com.aidenlive.castle.ui.components.StateArt
import com.aidenlive.castle.ui.components.StatePanel
import com.aidenlive.castle.ui.theme.CastleThemeExt
import com.aidenlive.castle.ui.theme.LocalLook
import java.util.Locale

@Composable
fun NowPlayingRoute(
    vm: NowPlayingViewModel,
    onBack: (() -> Unit)?,
    onQueue: () -> Unit,
    onSubtitles: () -> Unit,
    onAdd: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val state by vm.state.collectAsStateWithLifecycle()
    // The media notification (spec F4) needs this on Android 13+; asked once, when there is something to control.
    val notifications = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { }
    val context = LocalContext.current
    LaunchedEffect(state.active) {
        if (state.active && Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            notifications.launch(Manifest.permission.POST_NOTIFICATIONS)
        }
    }
    NowPlayingScreen(
        state = state,
        onBack = onBack,
        onPlayPause = vm::playPause,
        onBack10 = vm::back10,
        onForward30 = vm::forward30,
        onSeek = vm::seekTo,
        onPrevious = vm::previous,
        onNext = vm::next,
        onStop = vm::stop,
        onQueue = onQueue,
        onSubtitles = onSubtitles,
        onVolume = vm::setVolume,
        onAdd = onAdd,
        onDismissError = vm::dismissError,
        modifier = modifier,
    )
}

/** Everything Now Playing can ask for; shared by the three looks. */
@Immutable
class NowPlayingActions(
    val onBack: (() -> Unit)?,
    val onPlayPause: () -> Unit,
    val onBack10: () -> Unit,
    val onForward30: () -> Unit,
    val onSeek: (Long) -> Unit,
    val onPrevious: () -> Unit,
    val onNext: () -> Unit,
    val onStop: () -> Unit,
    val onQueue: () -> Unit,
    val onSubtitles: () -> Unit,
    val onVolume: (Float) -> Unit,
    val onAdd: () -> Unit,
    val onDismissError: () -> Unit,
)

/** Now Playing: one implementation per look (ADR 0013) over the same state and actions. */
@Composable
fun NowPlayingScreen(
    state: NowPlayingUi,
    onBack: (() -> Unit)?,
    onPlayPause: () -> Unit,
    onBack10: () -> Unit,
    onForward30: () -> Unit,
    onSeek: (Long) -> Unit,
    onPrevious: () -> Unit,
    onNext: () -> Unit,
    onStop: () -> Unit,
    onQueue: () -> Unit,
    onSubtitles: () -> Unit,
    onVolume: (Float) -> Unit,
    onAdd: () -> Unit,
    onDismissError: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val actions = NowPlayingActions(
        onBack, onPlayPause, onBack10, onForward30, onSeek, onPrevious, onNext, onStop, onQueue, onSubtitles, onVolume, onAdd, onDismissError,
    )
    if (!state.active) {
        NothingPlaying(onBack, modifier)
        return
    }
    when (LocalLook.current) {
        Look.CINEMA -> CinemaNowPlaying(state, actions, modifier)
        Look.SIGNAL -> SignalNowPlaying(state, actions, modifier)
        Look.GALLERY -> GalleryNowPlaying(state, actions, modifier)
    }
}

/** No session: a designed empty state (also the wide layout's detail pane). */
@Composable
fun NothingPlaying(onBack: (() -> Unit)?, modifier: Modifier = Modifier) {
    val c = CastleThemeExt.colors
    val backLabel = stringResource(R.string.back)
    val backAction: (@Composable () -> Unit)? = if (onBack != null) {
        { CastleButton(backLabel, onBack, kind = ButtonKind.SECONDARY) }
    } else {
        null
    }
    Box(
        modifier
            .fillMaxSize()
            .background(c.background)
            .windowInsetsPadding(WindowInsets.safeDrawing)
            .padding(24.dp),
        contentAlignment = Alignment.Center,
    ) {
        StatePanel(
            art = StateArt.NOTHING_PLAYING,
            title = stringResource(R.string.np_nothing),
            body = stringResource(R.string.np_nothing_body),
            actions = backAction,
        )
    }
}

/**
 * The scrubber's state, shared by the looks: the dragged fraction while a finger is down,
 * otherwise the playback position; [shownMs] is the time to print; [commit] seeks.
 */
class ScrubModel(
    val fraction: Float,
    val shownMs: Long,
    val onChange: (Float) -> Unit,
    val onFinished: () -> Unit,
    val label: String,
    val stateText: String,
)

@Composable
fun rememberScrubModel(state: NowPlayingUi, onSeek: (Long) -> Unit): ScrubModel {
    var dragging by remember { mutableStateOf<Float?>(null) }
    val duration = state.durationMs
    val drag = dragging
    val fraction = drag ?: if (duration != null && duration > 0) (state.positionMs.toFloat() / duration).coerceIn(0f, 1f) else 0f
    val shown = if (drag != null && duration != null) (drag * duration).toLong() else state.positionMs
    val label = stringResource(R.string.np_position)
    val spoken = if (duration != null) stringResource(R.string.np_position_value, spokenTime(shown), spokenTime(duration)) else spokenTime(shown)
    return ScrubModel(
        fraction = fraction,
        shownMs = shown,
        onChange = { dragging = it },
        onFinished = {
            val d = dragging
            if (d != null && duration != null) onSeek((d * duration).toLong())
            dragging = null
        },
        label = label,
        stateText = spoken,
    )
}

/** "08:24": Gallery's mono times, minutes always two digits. */
fun formatTimePadded(ms: Long): String {
    val total = ms.coerceAtLeast(0) / 1000
    val h = total / 3600
    val m = (total / 60) % 60
    val s = total % 60
    return if (h > 0) String.format(Locale.ROOT, "%d:%02d:%02d", h, m, s) else String.format(Locale.ROOT, "%02d:%02d", m, s)
}

/** The right-hand time: remaining ("−13:41"), Live, or Buffering. */
@Composable
fun trailingTime(state: NowPlayingUi, shownMs: Long, padded: Boolean = false): String {
    val d = state.durationMs
    return when {
        state.live -> stringResource(R.string.np_live)
        state.buffering -> stringResource(R.string.np_buffering)
        d != null && padded -> formatTimePadded(d)
        d != null -> "−" + formatTime((d - shownMs).coerceAtLeast(0))
        else -> ""
    }
}

/** "From your phone · 2 of 14": where the item came from and its place in the queue. */
@Composable
fun sourceLine(state: NowPlayingUi): String {
    val parts = buildList {
        if (state.showLocalNote) add(stringResource(R.string.np_from_phone))
        if (state.otherController) add(stringResource(R.string.np_from_other))
        val i = state.queueIndex
        if (i != null && state.queue.size > 1) add(stringResource(R.string.np_index, i + 1, state.queue.size))
    }
    return if (parts.isEmpty()) stringResource(R.string.np_on, state.receiverName) else parts.joinToString(" · ")
}

/** The title, or what the TV is doing when there is no item. */
@Composable
fun titleOf(state: NowPlayingUi): String =
    state.title ?: stringResource(if (state.state == PlaybackState.ENDED) R.string.np_ended else R.string.np_idle)

/** Play/Pause's spoken name. */
@Composable
fun playPauseLabel(state: NowPlayingUi): String = stringResource(if (state.playing) R.string.np_pause else R.string.np_play)

/** Whether Play/Pause can act. */
val NowPlayingUi.canPlayPause: Boolean get() = title != null || state == PlaybackState.ENDED

/** The status-light colour for the link to the TV. */
@Composable
fun linkColor(state: NowPlayingUi): Color {
    val c = CastleThemeExt.colors
    return when (state.link) {
        LinkState.CONNECTED -> c.success
        LinkState.RECONNECTING -> c.warning
        LinkState.LOST -> c.error
    }
}

/** Link trouble, session errors and playback errors, as notices. */
@Composable
fun NowPlayingBanners(state: NowPlayingUi, onDismissError: () -> Unit, modifier: Modifier = Modifier) {
    val link = state.link
    val error = state.error
    val playback = state.playbackError
    if (link == LinkState.CONNECTED && error == null && playback == null) return
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        when (link) {
            LinkState.CONNECTED -> Unit
            LinkState.RECONNECTING -> CastleNotice(stringResource(R.string.np_reconnecting, state.receiverName), null, NoticeTone.WARNING)
            LinkState.LOST -> CastleNotice(stringResource(R.string.np_lost, state.receiverName), null, NoticeTone.ERROR)
        }
        if (error != null) {
            CastleNotice(error.resolve(), null, NoticeTone.ERROR) {
                CastleButton(stringResource(R.string.ok), onDismissError, kind = ButtonKind.SECONDARY, height = 40.dp)
            }
        }
        if (playback != null) CastleNotice(playback, null, NoticeTone.ERROR)
    }
}

/** Volume, when the TV supports it: a speaker glyph and a scrubber in the look's style. */
@Composable
fun VolumeControl(state: NowPlayingUi, onVolume: (Float) -> Unit, style: ScrubStyle, active: Color, track: Color, modifier: Modifier = Modifier) {
    if (!state.canVolume) return
    val c = CastleThemeExt.colors
    var local by remember(state.volume) { mutableStateOf(state.volume?.toFloat() ?: 0.5f) }
    val label = stringResource(R.string.np_volume)
    Row(verticalAlignment = Alignment.CenterVertically, modifier = modifier.fillMaxWidth()) {
        Icon(painterResource(R.drawable.ic_volume), contentDescription = null, tint = c.textSecondary, modifier = Modifier.size(20.dp))
        ScrubBar(
            value = local,
            onValueChange = { local = it },
            onValueChangeFinished = { onVolume(local) },
            label = label,
            stateText = stringResource(R.string.np_volume_value, (local * 100).toInt()),
            style = style,
            activeColor = active,
            trackColor = track,
            steps = 20,
            modifier = Modifier.weight(1f).padding(start = 12.dp),
        )
    }
}

/** The local-files note (spec F4), small and muted. */
@Composable
fun LocalNote(state: NowPlayingUi, modifier: Modifier = Modifier) {
    if (!state.showLocalNote) return
    Text(stringResource(R.string.np_local_note), color = CastleThemeExt.colors.textMuted, fontSize = 13.sp, lineHeight = 18.sp, modifier = modifier)
}
