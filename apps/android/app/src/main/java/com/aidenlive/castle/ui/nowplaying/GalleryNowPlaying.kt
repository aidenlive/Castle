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
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.min
import androidx.compose.ui.unit.sp
import com.aidenlive.castle.R
import com.aidenlive.castle.ui.components.Artwork
import com.aidenlive.castle.ui.components.Caption
import com.aidenlive.castle.ui.components.CastleIconButton
import com.aidenlive.castle.ui.components.CastleRoundButton
import com.aidenlive.castle.ui.components.CategoryBadge
import com.aidenlive.castle.ui.components.Hairline
import com.aidenlive.castle.ui.components.ScrubBar
import com.aidenlive.castle.ui.components.ScrubStyle
import com.aidenlive.castle.ui.components.WordButton
import com.aidenlive.castle.ui.components.category
import com.aidenlive.castle.ui.components.receiverSharedBounds
import com.aidenlive.castle.ui.theme.CastleThemeExt
import com.aidenlive.castle.ui.theme.ControlStyle
import java.util.Locale

/**
 * Gallery Now Playing (docs/design/looks/C-nowplaying): the content full-bleed on top, big
 * type, a hairline scrubber, and the controls set as words around one primary Play.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun GalleryNowPlaying(state: NowPlayingUi, actions: NowPlayingActions, modifier: Modifier = Modifier) {
    val c = CastleThemeExt.colors
    val scrub = rememberScrubModel(state, actions.onSeek)
    BoxWithConstraints(modifier.fillMaxSize().background(c.background)) {
        val artHeight = min(420.dp, maxHeight * 0.48f)
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).heightIn(min = maxHeight),
            verticalArrangement = Arrangement.SpaceBetween,
        ) {
            Column {
                Box(
                    Modifier
                        .receiverSharedBounds(state.receiverId)
                        .fillMaxWidth()
                        .height(artHeight),
                ) {
                    Artwork(state.artwork, state.artSeed, Modifier.fillMaxSize(), contentDescription = stringResource(R.string.np_artwork, titleOf(state)))
                    val back = actions.onBack
                    if (back != null) {
                        CastleIconButton(
                            painterResource(R.drawable.ic_chevron_down), stringResource(R.string.close), back,
                            style = ControlStyle.FRAMED,
                            modifier = Modifier.statusBarsPadding().padding(start = 16.dp, top = 4.dp),
                        )
                    }
                }
                Column(
                    Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 24.dp)
                        .padding(top = 24.dp),
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                        val i = state.queueIndex
                        val counter = if (i != null && state.queue.isNotEmpty()) {
                            String.format(Locale.ROOT, "%02d / %02d · ", i + 1, state.queue.size)
                        } else {
                            ""
                        }
                        Caption(counter + state.receiverName, Modifier.weight(1f))
                        state.protocol?.let { CategoryBadge(it.category()) }
                    }
                    Text(
                        titleOf(state), color = c.text, fontSize = 40.sp, lineHeight = 42.sp, fontWeight = FontWeight(500),
                        letterSpacing = (-0.03).em, maxLines = 3, overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.padding(top = 12.dp).semantics { heading() },
                    )
                    state.subtitle?.let { Text(it, color = c.textSecondary, fontSize = 15.sp, modifier = Modifier.padding(top = 6.dp)) }
                    ScrubBar(
                        value = scrub.fraction,
                        onValueChange = scrub.onChange,
                        onValueChangeFinished = scrub.onFinished,
                        label = scrub.label,
                        stateText = scrub.stateText,
                        enabled = state.canSeek,
                        style = ScrubStyle.HAIRLINE,
                        activeColor = c.text,
                        trackColor = c.outlineSoft,
                        modifier = Modifier.padding(top = 12.dp),
                    )
                    Row(Modifier.fillMaxWidth().clearAndSetSemantics { }, horizontalArrangement = Arrangement.SpaceBetween) {
                        Text(formatTimePadded(scrub.shownMs), style = CastleThemeExt.style.caption.copy(fontSize = 12.sp, letterSpacing = 0.sp), color = c.textSecondary)
                        Text(
                            trailingTime(state, scrub.shownMs, padded = true),
                            style = CastleThemeExt.style.caption.copy(fontSize = 12.sp, letterSpacing = 0.sp),
                            color = if (state.live) c.errorText else c.textSecondary,
                        )
                    }
                    NowPlayingBanners(state, actions.onDismissError, Modifier.padding(top = 16.dp))
                }
            }
            Column(
                Modifier
                    .fillMaxWidth()
                    .windowInsetsPadding(WindowInsets.navigationBars)
                    .padding(horizontal = 24.dp)
                    .padding(top = 24.dp, bottom = 24.dp),
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                    modifier = Modifier.fillMaxWidth().padding(top = 16.dp),
                ) {
                    WordButton(stringResource(R.string.np_previous), actions.onPrevious, enabled = state.hasPrevious)
                    WordButton("−10", actions.onBack10, enabled = state.canSeek, contentDescription = stringResource(R.string.np_back10))
                    CastleRoundButton(actions.onPlayPause, playPauseLabel(state), size = 76.dp, fill = c.primary, enabled = state.canPlayPause) {
                        Icon(
                            painterResource(if (state.playing) R.drawable.ic_pause_fill else R.drawable.ic_play_fill),
                            contentDescription = null, tint = c.onPrimary, modifier = Modifier.size(26.dp),
                        )
                    }
                    WordButton("+30", actions.onForward30, enabled = state.canSeek, contentDescription = stringResource(R.string.np_forward30))
                    WordButton(stringResource(R.string.np_next), actions.onNext, enabled = state.hasNext)
                }
                Hairline(Modifier.padding(top = 20.dp))
                FlowRow(
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                    modifier = Modifier.fillMaxWidth().padding(top = 10.dp),
                ) {
                    val more = (state.queue.size - 1 - (state.queueIndex ?: 0)).coerceAtLeast(0)
                    WordButton(
                        if (more > 0) pluralStringResource(R.plurals.np_queue_more, more, more) else stringResource(R.string.np_queue),
                        actions.onQueue, color = c.textSecondary, fontSize = 15,
                    )
                    if (state.textTracks.isNotEmpty()) WordButton(stringResource(R.string.np_subtitles), actions.onSubtitles, color = c.textSecondary, fontSize = 15)
                    WordButton(stringResource(R.string.np_add), actions.onAdd, color = c.textSecondary, fontSize = 15)
                    WordButton(stringResource(R.string.np_stop), actions.onStop, color = c.textSecondary, fontSize = 15)
                }
                VolumeControl(state, actions.onVolume, ScrubStyle.HAIRLINE, c.text, c.outlineSoft, Modifier.padding(top = 8.dp))
                LocalNote(state, Modifier.padding(top = 8.dp))
            }
        }
    }
}
