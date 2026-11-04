package com.aidenlive.castle.ui.nowplaying

import androidx.compose.foundation.background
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.min
import androidx.compose.ui.unit.sp
import com.aidenlive.castle.R
import com.aidenlive.castle.ui.common.formatTime
import com.aidenlive.castle.ui.components.Artwork
import com.aidenlive.castle.ui.components.BlurredBackdrop
import com.aidenlive.castle.ui.components.ButtonKind
import com.aidenlive.castle.ui.components.Caption
import com.aidenlive.castle.ui.components.CastleButton
import com.aidenlive.castle.ui.components.CastleIconButton
import com.aidenlive.castle.ui.components.CastleRoundButton
import com.aidenlive.castle.ui.components.ScrubBar
import com.aidenlive.castle.ui.components.ScrubStyle
import com.aidenlive.castle.ui.components.StatusDot
import com.aidenlive.castle.ui.components.receiverSharedBounds
import com.aidenlive.castle.ui.components.rememberContentTone
import com.aidenlive.castle.ui.theme.CastleThemeExt
import com.aidenlive.castle.ui.theme.ControlStyle

/**
 * Cinema Now Playing (docs/design/looks/A-nowplaying): full-bleed artwork over a blurred,
 * content-coloured backdrop; large white transport; glass chips.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun CinemaNowPlaying(state: NowPlayingUi, actions: NowPlayingActions, modifier: Modifier = Modifier) {
    val c = CastleThemeExt.colors
    val tone = rememberContentTone(state.artwork, state.artSeed)
    val scrub = rememberScrubModel(state, actions.onSeek)
    Box(modifier.fillMaxSize().background(c.background)) {
        BlurredBackdrop(state.artwork, state.artSeed, tone, page = c.background, modifier = Modifier.fillMaxSize())
        BoxWithConstraints(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing)) {
            val art: Dp = min(min(maxWidth - 48.dp, 360.dp), maxHeight * 0.42f)
            Column(
                Modifier
                    .fillMaxSize()
                    .verticalScroll(rememberScrollState())
                    .heightIn(min = maxHeight)
                    .padding(horizontal = 24.dp)
                    .padding(top = 8.dp, bottom = 28.dp),
                verticalArrangement = Arrangement.SpaceBetween,
            ) {
                Column(verticalArrangement = Arrangement.spacedBy(0.dp)) {
                    CinemaTopBar(state, actions)
                    NowPlayingBanners(state, actions.onDismissError, Modifier.padding(top = 16.dp))
                    Box(
                        Modifier
                            .padding(top = 28.dp)
                            .align(Alignment.CenterHorizontally)
                            .receiverSharedBounds(state.receiverId)
                            .size(art)
                            .shadow(40.dp, RoundedCornerShape(CastleThemeExt.style.heroRadius), ambientColor = tone, spotColor = tone)
                            .clip(RoundedCornerShape(CastleThemeExt.style.heroRadius)),
                    ) {
                        Artwork(
                            state.artwork, state.artSeed, Modifier.fillMaxSize(),
                            contentDescription = stringResource(R.string.np_artwork, titleOf(state)),
                        )
                    }
                    Column(Modifier.padding(top = 28.dp)) {
                        Caption(sourceLine(state), color = c.textMuted)
                        Text(
                            titleOf(state), color = c.text, fontSize = 30.sp, fontWeight = FontWeight(500), letterSpacing = (-0.025).em,
                            lineHeight = 34.sp, maxLines = 3, overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.padding(top = 6.dp).semantics { heading() },
                        )
                        state.subtitle?.let { Text(it, color = c.textSecondary, fontSize = 15.sp, modifier = Modifier.padding(top = 4.dp)) }
                    }
                    Column(Modifier.padding(top = 14.dp)) {
                        ScrubBar(
                            value = scrub.fraction,
                            onValueChange = scrub.onChange,
                            onValueChangeFinished = scrub.onFinished,
                            label = scrub.label,
                            stateText = scrub.stateText,
                            enabled = state.canSeek,
                            style = ScrubStyle.BAR,
                            activeColor = c.text,
                            trackColor = c.text.copy(alpha = 0.16f),
                        )
                        Row(Modifier.fillMaxWidth().clearAndSetSemantics { }, horizontalArrangement = Arrangement.SpaceBetween) {
                            Text(formatTime(scrub.shownMs), color = c.textMuted, fontSize = 13.sp)
                            Text(trailingTime(state, scrub.shownMs), color = if (state.live) c.errorText else c.textMuted, fontSize = 13.sp)
                        }
                    }
                }
                Column(Modifier.padding(top = 24.dp), verticalArrangement = Arrangement.spacedBy(24.dp)) {
                    CinemaTransport(state, actions)
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(10.dp, Alignment.CenterHorizontally),
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        if (state.textTracks.isNotEmpty()) {
                            CastleButton(stringResource(R.string.np_subtitles), actions.onSubtitles, kind = ButtonKind.SECONDARY, height = 40.dp)
                        }
                        CastleButton(stringResource(R.string.np_add), actions.onAdd, kind = ButtonKind.SECONDARY, height = 40.dp)
                        CastleButton(stringResource(R.string.np_stop), actions.onStop, kind = ButtonKind.SECONDARY, height = 40.dp)
                    }
                    VolumeControl(state, actions.onVolume, ScrubStyle.BAR, c.text, c.text.copy(alpha = 0.16f))
                    LocalNote(state)
                }
            }
        }
    }
}

@Composable
private fun CinemaTopBar(state: NowPlayingUi, actions: NowPlayingActions) {
    val c = CastleThemeExt.colors
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
        val back = actions.onBack
        if (back != null) {
            CastleIconButton(painterResource(R.drawable.ic_chevron_down), stringResource(R.string.close), back, style = ControlStyle.GLASS, fill = c.scrimStrong)
        } else {
            Box(Modifier.size(48.dp))
        }
        Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier
                    .heightIn(min = 36.dp)
                    .clip(CircleShape)
                    .background(c.scrimStrong)
                    .padding(horizontal = 14.dp, vertical = 6.dp)
                    .semantics(mergeDescendants = true) { },
            ) {
                StatusDot(linkColor(state))
                Text(state.receiverName, color = c.text, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        CastleIconButton(painterResource(R.drawable.ic_queue), stringResource(R.string.np_queue), actions.onQueue, style = ControlStyle.GLASS, fill = c.scrimStrong)
    }
}

/** Previous, back 10, the big white Play/Pause with a primary glow, forward 30, next. */
@Composable
private fun CinemaTransport(state: NowPlayingUi, actions: NowPlayingActions) {
    val c = CastleThemeExt.colors
    Row(
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier.fillMaxWidth().padding(horizontal = 2.dp),
    ) {
        CastleRoundButton(actions.onPrevious, stringResource(R.string.np_previous), enabled = state.hasPrevious) {
            Icon(painterResource(R.drawable.ic_prev_fill), contentDescription = null, tint = if (state.hasPrevious) c.text else c.textDisabled, modifier = Modifier.size(28.dp))
        }
        CastleRoundButton(actions.onBack10, stringResource(R.string.np_back10), enabled = state.canSeek) {
            SeekGlyph(back = true, enabled = state.canSeek)
        }
        CastleRoundButton(
            actions.onPlayPause,
            playPauseLabel(state),
            size = 84.dp,
            fill = c.text,
            enabled = state.canPlayPause,
            modifier = Modifier.shadow(28.dp, CircleShape, ambientColor = c.primary, spotColor = c.primary),
        ) {
            Icon(
                painterResource(if (state.playing) R.drawable.ic_pause_fill else R.drawable.ic_play_fill),
                contentDescription = null, tint = c.background, modifier = Modifier.size(30.dp),
            )
        }
        CastleRoundButton(actions.onForward30, stringResource(R.string.np_forward30), enabled = state.canSeek) {
            SeekGlyph(back = false, enabled = state.canSeek)
        }
        CastleRoundButton(actions.onNext, stringResource(R.string.np_next), enabled = state.hasNext) {
            Icon(painterResource(R.drawable.ic_next_fill), contentDescription = null, tint = if (state.hasNext) c.text else c.textDisabled, modifier = Modifier.size(28.dp))
        }
    }
}

/** The circular arrow with "10" or "30" inside, as in the reference. */
@Composable
internal fun SeekGlyph(back: Boolean, enabled: Boolean) {
    val c = CastleThemeExt.colors
    val tint = if (enabled) c.text else c.textDisabled
    Box(contentAlignment = Alignment.Center, modifier = Modifier.size(30.dp)) {
        Icon(painterResource(if (back) R.drawable.ic_replay else R.drawable.ic_refresh), contentDescription = null, tint = tint, modifier = Modifier.size(30.dp))
        Text(if (back) "10" else "30", color = tint, fontSize = 8.sp, fontWeight = FontWeight(600), modifier = Modifier.padding(top = 1.dp))
    }
}
