package com.aidenlive.castle.ui.nowplaying

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.min
import androidx.compose.ui.unit.sp
import com.aidenlive.castle.R
import com.aidenlive.castle.data.adapters.LinkState
import com.aidenlive.castle.ui.common.formatTime
import com.aidenlive.castle.ui.components.Artwork
import com.aidenlive.castle.ui.components.ButtonKind
import com.aidenlive.castle.ui.components.Caption
import com.aidenlive.castle.ui.components.CastleButton
import com.aidenlive.castle.ui.components.CastleIconButton
import com.aidenlive.castle.ui.components.CastleRoundButton
import com.aidenlive.castle.ui.components.RingScrubber
import com.aidenlive.castle.ui.components.ScrubStyle
import com.aidenlive.castle.ui.components.receiverSharedBounds
import com.aidenlive.castle.ui.theme.CastleThemeExt
import com.aidenlive.castle.ui.theme.ControlStyle

/**
 * Signal Now Playing (docs/design/looks/B-nowplaying): the artwork in a circle with progress
 * as a ring around it; the ring's thumb drags to seek. Round controls, outlined pills.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun SignalNowPlaying(state: NowPlayingUi, actions: NowPlayingActions, modifier: Modifier = Modifier) {
    val c = CastleThemeExt.colors
    val scrub = rememberScrubModel(state, actions.onSeek)
    val outline = c.text.copy(alpha = 0.18f)
    Box(modifier.fillMaxSize().background(c.background)) {
        BoxWithConstraints(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing)) {
            val ring = min(min(maxWidth - 48.dp, 340.dp), maxHeight * 0.44f)
            Column(
                Modifier
                    .fillMaxSize()
                    .verticalScroll(rememberScrollState())
                    .heightIn(min = maxHeight)
                    .padding(horizontal = 24.dp)
                    .padding(top = 8.dp, bottom = 28.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.SpaceBetween,
            ) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                        val back = actions.onBack
                        if (back != null) {
                            CastleIconButton(painterResource(R.drawable.ic_chevron_down), stringResource(R.string.close), back, style = ControlStyle.OUTLINE)
                        } else {
                            Box(Modifier.size(48.dp))
                        }
                        Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                            val live = state.link == LinkState.CONNECTED
                            Caption(
                                "● " + if (live) stringResource(R.string.np_live_on, state.receiverName) else stringResource(R.string.np_reconnecting, state.receiverName),
                                color = if (live) c.primaryText else c.warningText,
                            )
                        }
                        CastleIconButton(painterResource(R.drawable.ic_queue), stringResource(R.string.np_queue), actions.onQueue, style = ControlStyle.OUTLINE)
                    }
                    NowPlayingBanners(state, actions.onDismissError, Modifier.padding(top = 16.dp))
                    RingScrubber(
                        value = scrub.fraction,
                        onValueChange = scrub.onChange,
                        onValueChangeFinished = scrub.onFinished,
                        label = scrub.label,
                        stateText = scrub.stateText,
                        activeColor = c.primary,
                        trackColor = c.text.copy(alpha = 0.12f),
                        thumbColor = c.text,
                        enabled = state.canSeek,
                        modifier = Modifier
                            .padding(top = 40.dp)
                            .receiverSharedBounds(state.receiverId)
                            .size(ring),
                    ) {
                        Artwork(state.artwork, state.artSeed, Modifier.fillMaxSize(), contentDescription = stringResource(R.string.np_artwork, titleOf(state)))
                    }
                    Text(
                        titleOf(state), color = c.text, fontSize = 28.sp, fontWeight = FontWeight(500), letterSpacing = (-0.02).em,
                        textAlign = TextAlign.Center, maxLines = 3, overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.padding(top = 32.dp).semantics { heading() },
                    )
                    val time = when {
                        state.live -> stringResource(R.string.np_live)
                        state.buffering -> stringResource(R.string.np_buffering)
                        state.durationMs != null -> stringResource(R.string.np_time_of, formatTime(scrub.shownMs), formatTime(state.durationMs))
                        else -> formatTime(scrub.shownMs)
                    }
                    Text(
                        time + " · " + sourceLine(state),
                        color = c.textSecondary, fontSize = 15.sp, textAlign = TextAlign.Center,
                        modifier = Modifier.padding(top = 6.dp),
                    )
                }
                Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(22.dp),
                    modifier = Modifier.padding(top = 28.dp),
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(22.dp)) {
                        CastleRoundButton(actions.onBack10, stringResource(R.string.np_back10), size = 56.dp, border = outline, enabled = state.canSeek) {
                            Text("−10", color = if (state.canSeek) c.text else c.textDisabled, fontSize = 15.sp)
                        }
                        Box(
                            contentAlignment = Alignment.Center,
                            modifier = Modifier
                                .size(112.dp)
                                .border(12.dp, c.primary.copy(alpha = 0.16f), CircleShape),
                        ) {
                            CastleRoundButton(actions.onPlayPause, playPauseLabel(state), size = 88.dp, fill = c.primary, enabled = state.canPlayPause) {
                                Icon(
                                    painterResource(if (state.playing) R.drawable.ic_pause_fill else R.drawable.ic_play_fill),
                                    contentDescription = null, tint = c.onPrimary, modifier = Modifier.size(30.dp),
                                )
                            }
                        }
                        CastleRoundButton(actions.onForward30, stringResource(R.string.np_forward30), size = 56.dp, border = outline, enabled = state.canSeek) {
                            Text("+30", color = if (state.canSeek) c.text else c.textDisabled, fontSize = 15.sp)
                        }
                    }
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        CastleButton(stringResource(R.string.np_previous), actions.onPrevious, kind = ButtonKind.SECONDARY, height = 40.dp, enabled = state.hasPrevious)
                        CastleButton(stringResource(R.string.np_next), actions.onNext, kind = ButtonKind.SECONDARY, height = 40.dp, enabled = state.hasNext)
                        if (state.textTracks.isNotEmpty()) {
                            CastleButton(stringResource(R.string.np_subtitles), actions.onSubtitles, kind = ButtonKind.SECONDARY, height = 40.dp)
                        }
                        CastleButton(stringResource(R.string.np_add), actions.onAdd, kind = ButtonKind.SECONDARY, height = 40.dp)
                        CastleButton(stringResource(R.string.np_stop), actions.onStop, kind = ButtonKind.SECONDARY, height = 40.dp)
                    }
                    VolumeControl(state, actions.onVolume, ScrubStyle.BAR, c.primary, c.text.copy(alpha = 0.12f))
                    LocalNote(state)
                }
            }
        }
    }
}
