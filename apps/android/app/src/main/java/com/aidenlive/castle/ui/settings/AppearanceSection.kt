package com.aidenlive.castle.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.aidenlive.castle.R
import com.aidenlive.castle.core.receiver.Protocol
import com.aidenlive.castle.core.receiver.ReceiverKind
import com.aidenlive.castle.data.settings.Look
import com.aidenlive.castle.ui.components.LocalScreenAnimationScope
import com.aidenlive.castle.ui.components.LocalSharedTransitionScope
import com.aidenlive.castle.ui.components.pressScale
import com.aidenlive.castle.ui.home.HomeScreen
import com.aidenlive.castle.ui.home.HomeUiState
import com.aidenlive.castle.ui.home.ReceiverRowUi
import com.aidenlive.castle.ui.home.RowState
import com.aidenlive.castle.ui.theme.CastlePrimaryOptions
import com.aidenlive.castle.ui.theme.CastleTheme
import com.aidenlive.castle.ui.theme.CastleThemeExt

/** The look's name and one-line feel, for the cards and TalkBack. */
private fun lookName(look: Look): Int = when (look) {
    Look.CINEMA -> R.string.look_cinema
    Look.SIGNAL -> R.string.look_signal
    Look.GALLERY -> R.string.look_gallery
}

private fun lookFeel(look: Look): Int = when (look) {
    Look.CINEMA -> R.string.look_cinema_feel
    Look.SIGNAL -> R.string.look_signal_feel
    Look.GALLERY -> R.string.look_gallery_feel
}

/** Each primary family's spoken name ("Pink"). */
private fun familyName(family: String): Int = when (family) {
    "pink" -> R.string.color_pink
    "red" -> R.string.color_red
    "orange" -> R.string.color_orange
    "amber" -> R.string.color_amber
    "yellow" -> R.string.color_yellow
    "lime" -> R.string.color_lime
    "green" -> R.string.color_green
    "emerald" -> R.string.color_emerald
    "teal" -> R.string.color_teal
    "cyan" -> R.string.color_cyan
    "sky" -> R.string.color_sky
    "blue" -> R.string.color_blue
    "indigo" -> R.string.color_indigo
    "violet" -> R.string.color_violet
    else -> R.string.color_purple
}

/**
 * Settings › Appearance (ADR 0013): Look as three cards, each a live miniature of Home drawn
 * by that look's real components in the chosen colour; Colour as the fifteen primary
 * families. Both apply at once.
 */
@Composable
fun AppearanceSection(look: Look, primary: String, onLook: (Look) -> Unit, onPrimary: (String) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.fillMaxWidth().selectableGroup()) {
            for (l in Look.entries) {
                LookCard(l, primary, selected = l == look, onClick = { onLook(l) }, modifier = Modifier.weight(1f))
            }
        }
        ColourSwatches(primary, onPrimary)
    }
}

@Composable
private fun LookCard(look: Look, primary: String, selected: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val c = CastleThemeExt.colors
    val name = stringResource(lookName(look))
    val feel = stringResource(lookFeel(look))
    val selectedText = stringResource(R.string.a11y_selected)
    val shape = RoundedCornerShape(CastleThemeExt.style.tileRadius + 4.dp)
    Column(
        verticalArrangement = Arrangement.spacedBy(8.dp),
        modifier = modifier
            .selectable(selected = selected, role = Role.RadioButton, onClick = onClick)
            .clearAndSetSemantics {
                contentDescription = "$name. $feel"
                role = Role.RadioButton
                this.selected = selected
                if (selected) stateDescription = selectedText
                this.onClick { onClick(); true }
            },
    ) {
        Box(
            Modifier
                .fillMaxWidth()
                .aspectRatio(390f / 700f)
                .clip(shape)
                .border(if (selected) 2.dp else 1.dp, if (selected) c.primary else c.outlineSoft, shape),
        ) {
            LookPreview(look, primary, onClick, Modifier.fillMaxSize())
            if (selected) {
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(6.dp)
                        .size(22.dp)
                        .clip(CircleShape)
                        .background(c.primary),
                ) {
                    Icon(painterResource(R.drawable.ic_check), contentDescription = null, tint = c.onPrimary, modifier = Modifier.size(14.dp))
                }
            }
        }
        Column {
            Text(name, color = c.text, fontSize = 15.sp, fontWeight = FontWeight(500))
            Text(feel, color = c.textMuted, fontSize = 12.sp, lineHeight = 16.sp)
        }
    }
}

/** Sample TVs for the miniatures (never real devices). */
@Composable
private fun previewState(): HomeUiState {
    val living = stringResource(R.string.preview_living_room)
    val bedroom = stringResource(R.string.preview_bedroom)
    val studio = stringResource(R.string.preview_studio)
    val sony = stringResource(R.string.preview_sony)
    val beach = stringResource(R.string.preview_beach)
    return remember(living, bedroom, studio, sony, beach) {
        HomeUiState(
            ready = listOf(
                ReceiverRowUi("preview:living", living, ReceiverKind.ROKU, RowState.PLAYING, Protocol.CRP),
                ReceiverRowUi("preview:bedroom", bedroom, ReceiverKind.CHROMECAST, RowState.READY, Protocol.CAST),
                ReceiverRowUi("preview:studio", studio, ReceiverKind.TV, RowState.READY, Protocol.DLNA),
            ),
            nearby = listOf(ReceiverRowUi("preview:sony", sony, ReceiverKind.TV, RowState.NEEDS_PAIRING, Protocol.DLNA)),
            playingReceiverId = "preview:living",
            playingTitle = beach,
            playingItemId = "preview:beach",
        )
    }
}

/**
 * A live miniature: the look's real Home at phone size (390 × 844 dp), scaled to fit, in
 * that look's theme with [primary]. Font scale is pinned so the miniature keeps its shape;
 * it is decorative for TalkBack and ignores touches (the card above it takes them).
 */
@OptIn(ExperimentalSharedTransitionApi::class)
@Composable
private fun LookPreview(look: Look, primary: String, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val density = LocalDensity.current
    val state = previewState()
    BoxWithConstraints(modifier.clearAndSetSemantics { }) {
        val scale = maxWidth / 390.dp
        CompositionLocalProvider(
            LocalDensity provides Density(density.density, fontScale = 1f),
            LocalSharedTransitionScope provides null,
            LocalScreenAnimationScope provides null,
        ) {
            CastleTheme(look = look, primary = primary) {
                Box(
                    Modifier
                        .wrapContentSize(Alignment.TopStart, unbounded = true)
                        .requiredSize(390.dp, 844.dp)
                        .graphicsLayer {
                            scaleX = scale
                            scaleY = scale
                            transformOrigin = TransformOrigin(0f, 0f)
                        },
                ) {
                    HomeScreen(
                        state = state, pending = null, onRefresh = {}, onRow = {}, onAddByAddress = {}, onSettings = {},
                        onOpenNowPlaying = {}, onClearPending = {}, onAllowLan = {}, onOpenAppSettings = {}, onOpenWifi = {},
                    )
                }
            }
        }
        // On top of the miniature, so its own buttons never receive a touch: a tap chooses the look.
        Box(
            Modifier
                .fillMaxSize()
                .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null, onClick = onClick),
        )
    }
}

/**
 * The fifteen primary families as round swatches in the current theme's shade. The chosen
 * one has a ring; TalkBack reads "Pink, selected".
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ColourSwatches(primary: String, onPrimary: (String) -> Unit) {
    val c = CastleThemeExt.colors
    val options = if (CastleThemeExt.style.dark) CastlePrimaryOptions.dark else CastlePrimaryOptions.light
    val selectedText = stringResource(R.string.a11y_selected)
    FlowRow(
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp),
        modifier = Modifier.fillMaxWidth().selectableGroup(),
    ) {
        for (family in CastlePrimaryOptions.families) {
            val swatch = options[family]?.primary ?: Color.Gray
            val selected = family == primary
            val name = stringResource(familyName(family))
            val interaction = remember { MutableInteractionSource() }
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .size(48.dp)
                    .pressScale(interaction)
                    .selectable(selected = selected, interactionSource = interaction, indication = null, role = Role.RadioButton) { onPrimary(family) }
                    .clearAndSetSemantics {
                        contentDescription = name
                        role = Role.RadioButton
                        this.selected = selected
                        if (selected) stateDescription = selectedText
                        this.onClick { onPrimary(family); true }
                    },
            ) {
                if (selected) Box(Modifier.size(46.dp).border(2.dp, c.text, CircleShape))
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier.size(if (selected) 34.dp else 38.dp).clip(CircleShape).background(swatch),
                ) {
                    if (selected) {
                        Icon(painterResource(R.drawable.ic_check), contentDescription = null, tint = options[family]?.onPrimary ?: c.background, modifier = Modifier.size(18.dp))
                    }
                }
            }
        }
    }
}
