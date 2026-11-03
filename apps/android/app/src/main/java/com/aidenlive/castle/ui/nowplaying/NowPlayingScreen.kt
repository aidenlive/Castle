package com.aidenlive.castle.ui.nowplaying

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.annotation.DrawableRes
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.ContextCompat
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.aidenlive.castle.R
import com.aidenlive.castle.core.crp.Kind
import com.aidenlive.castle.core.crp.PlaybackState
import com.aidenlive.castle.data.adapters.LinkState
import com.aidenlive.castle.ui.common.Notice
import com.aidenlive.castle.ui.common.NoticeTone
import com.aidenlive.castle.ui.common.formatTime
import com.aidenlive.castle.ui.common.resolve
import com.aidenlive.castle.ui.common.spokenTime
import com.aidenlive.castle.ui.theme.CastleSpace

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

@OptIn(ExperimentalMaterial3Api::class)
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
    Scaffold(
        modifier = modifier,
        topBar = {
            TopAppBar(
                title = { Text(stringResource(R.string.np_on, state.receiverName), maxLines = 1, overflow = TextOverflow.Ellipsis) },
                navigationIcon = {
                    if (onBack != null) {
                        IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = stringResource(R.string.back)) }
                    }
                },
                colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.background),
            )
        },
        containerColor = MaterialTheme.colorScheme.background,
    ) { padding ->
        Column(
            Modifier
                .padding(padding)
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = CastleSpace.s5),
            verticalArrangement = Arrangement.spacedBy(CastleSpace.s4),
        ) {
            if (!state.active) {
                Text(stringResource(R.string.np_nothing), style = MaterialTheme.typography.headlineSmall)
                return@Column
            }
            LinkBanner(state)
            state.error?.let { e ->
                Notice(e.resolve(), null, NoticeTone.ERROR) { TextButton(onClick = onDismissError) { Text(stringResource(R.string.ok)) } }
            }
            state.playbackError?.let { Notice(it, null, NoticeTone.ERROR) }
            Artwork(state)
            Column(Modifier.semantics(mergeDescendants = true) {}) {
                Text(
                    state.title ?: stringResource(if (state.state == PlaybackState.ENDED) R.string.np_ended else R.string.np_idle),
                    style = MaterialTheme.typography.headlineSmall,
                    maxLines = 3,
                    overflow = TextOverflow.Ellipsis,
                )
                state.subtitle?.let { Text(it, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant) }
                if (state.otherController) {
                    Text(stringResource(R.string.np_other_controller), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            Scrubber(state, onSeek)
            Transport(state, onPlayPause, onBack10, onForward30, onPrevious, onNext)
            Row(horizontalArrangement = Arrangement.spacedBy(CastleSpace.s2), modifier = Modifier.fillMaxWidth()) {
                OutlinedButton(onClick = onQueue, modifier = Modifier.heightIn(min = 48.dp)) {
                    Icon(painterResource(R.drawable.ic_queue), contentDescription = null, modifier = Modifier.size(18.dp))
                    Text(stringResource(R.string.np_queue), modifier = Modifier.padding(start = CastleSpace.s2))
                }
                if (state.textTracks.isNotEmpty()) {
                    OutlinedButton(onClick = onSubtitles, modifier = Modifier.heightIn(min = 48.dp)) {
                        Icon(painterResource(R.drawable.ic_subtitles), contentDescription = null, modifier = Modifier.size(18.dp))
                        Text(stringResource(R.string.np_subtitles), modifier = Modifier.padding(start = CastleSpace.s2))
                    }
                }
                OutlinedButton(onClick = onAdd, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.np_add)) }
            }
            if (state.canVolume) VolumeRow(state.volume, onVolume)
            OutlinedButton(
                onClick = onStop,
                modifier = Modifier.heightIn(min = 48.dp),
                colors = androidx.compose.material3.ButtonDefaults.outlinedButtonColors(contentColor = MaterialTheme.colorScheme.error),
            ) {
                Icon(painterResource(R.drawable.ic_stop), contentDescription = null, modifier = Modifier.size(18.dp))
                Text(stringResource(R.string.np_stop), modifier = Modifier.padding(start = CastleSpace.s2))
            }
            if (state.showLocalNote) {
                Text(stringResource(R.string.np_local_note), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

@Composable
private fun LinkBanner(state: NowPlayingUi) {
    when (state.link) {
        LinkState.CONNECTED -> Unit
        LinkState.RECONNECTING -> Notice(stringResource(R.string.np_reconnecting, state.receiverName), null, NoticeTone.WARNING, Modifier.semantics { liveRegion = LiveRegionMode.Polite })
        LinkState.LOST -> Notice(stringResource(R.string.np_lost, state.receiverName), null, NoticeTone.ERROR, Modifier.semantics { liveRegion = LiveRegionMode.Polite })
    }
}

@Composable
private fun Artwork(state: NowPlayingUi) {
    Box(
        Modifier
            .fillMaxWidth()
            .widthIn(max = 560.dp)
            .aspectRatio(16f / 9f)
            .clip(MaterialTheme.shapes.large)
            .background(MaterialTheme.colorScheme.surfaceContainerHigh),
        contentAlignment = Alignment.Center,
    ) {
        val art = state.artwork
        if (art != null) {
            Image(art, contentDescription = null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
        } else {
            val icon = when (state.kind) {
                Kind.AUDIO -> R.drawable.ic_music
                Kind.IMAGE -> R.drawable.ic_photo
                else -> R.drawable.ic_tv
            }
            Icon(painterResource(icon), contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(56.dp))
        }
    }
}

/** Adjustable control with spoken time; a buffering spinner replaces the thumb (spec F4). */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Scrubber(state: NowPlayingUi, onSeek: (Long) -> Unit) {
    val duration = state.durationMs
    var dragging by remember { mutableStateOf<Float?>(null) }
    val interaction = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    val drag = dragging
    val fraction = drag ?: if (duration != null && duration > 0) (state.positionMs.toFloat() / duration).coerceIn(0f, 1f) else 0f
    val shownPos = if (drag != null && duration != null) (drag * duration).toLong() else state.positionMs
    val label = stringResource(R.string.np_position)
    val spoken = if (duration != null) stringResource(R.string.np_position_value, spokenTime(shownPos), spokenTime(duration)) else spokenTime(shownPos)
    Column {
        Slider(
            value = fraction,
            onValueChange = { dragging = it },
            onValueChangeFinished = {
                val d = dragging
                if (d != null && duration != null) onSeek((d * duration).toLong())
                dragging = null
            },
            enabled = state.canSeek,
            interactionSource = interaction,
            thumb = {
                if (state.buffering && dragging == null) {
                    CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
                } else {
                    SliderDefaults.Thumb(interactionSource = interaction, enabled = state.canSeek)
                }
            },
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = 48.dp)
                .semantics {
                    contentDescription = label
                    stateDescription = spoken
                },
        )
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text(formatTime(shownPos), style = MaterialTheme.typography.labelMedium)
            when {
                state.live -> Text(stringResource(R.string.np_live), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.error)
                state.buffering -> Text(stringResource(R.string.np_buffering), style = MaterialTheme.typography.labelMedium)
                duration != null -> Text("-" + formatTime((duration - shownPos).coerceAtLeast(0)), style = MaterialTheme.typography.labelMedium)
            }
        }
    }
}

@Composable
private fun Transport(
    state: NowPlayingUi,
    onPlayPause: () -> Unit,
    onBack10: () -> Unit,
    onForward30: () -> Unit,
    onPrevious: () -> Unit,
    onNext: () -> Unit,
) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceEvenly, verticalAlignment = Alignment.CenterVertically) {
        TransportButton(R.drawable.ic_skip_previous, stringResource(R.string.np_previous), onPrevious, state.hasPrevious)
        TransportButton(R.drawable.ic_rewind, stringResource(R.string.np_back10), onBack10, state.canSeek, caption = "10")
        FilledIconButton(
            onClick = onPlayPause,
            enabled = state.title != null || state.state == PlaybackState.ENDED,
            modifier = Modifier.size(72.dp),
            colors = IconButtonDefaults.filledIconButtonColors(),
        ) {
            Icon(
                painterResource(if (state.playing) R.drawable.ic_pause else R.drawable.ic_play),
                contentDescription = stringResource(if (state.playing) R.string.np_pause else R.string.np_play),
                modifier = Modifier.size(36.dp),
            )
        }
        TransportButton(R.drawable.ic_forward, stringResource(R.string.np_forward30), onForward30, state.canSeek, caption = "30")
        TransportButton(R.drawable.ic_skip_next, stringResource(R.string.np_next), onNext, state.hasNext)
    }
}

@Composable
private fun TransportButton(@DrawableRes icon: Int, label: String, onClick: () -> Unit, enabled: Boolean, caption: String? = null) {
    IconButton(onClick = onClick, enabled = enabled, modifier = Modifier.size(56.dp)) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Icon(painterResource(icon), contentDescription = label)
            if (caption != null) Text(caption, style = MaterialTheme.typography.labelSmall)
        }
    }
}

@Composable
private fun VolumeRow(volume: Double?, onVolume: (Float) -> Unit) {
    var local by remember(volume) { mutableStateOf(volume?.toFloat() ?: 0.5f) }
    val label = stringResource(R.string.np_volume)
    Row(verticalAlignment = Alignment.CenterVertically) {
        Icon(painterResource(R.drawable.ic_volume), contentDescription = null)
        Slider(
            value = local,
            onValueChange = { local = it },
            onValueChangeFinished = { onVolume(local) },
            modifier = Modifier
                .weight(1f)
                .padding(start = CastleSpace.s3)
                .semantics { contentDescription = label },
        )
    }
}
