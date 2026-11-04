package com.aidenlive.castle.ui.home

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import com.aidenlive.castle.R
import com.aidenlive.castle.ui.PendingShare
import com.aidenlive.castle.ui.common.kindIcon
import com.aidenlive.castle.ui.common.kindLabel
import com.aidenlive.castle.ui.components.AmbientGlow
import com.aidenlive.castle.ui.components.Artwork
import com.aidenlive.castle.ui.components.ButtonKind
import com.aidenlive.castle.ui.components.Caption
import com.aidenlive.castle.ui.components.CastleButton
import com.aidenlive.castle.ui.components.CastleCard
import com.aidenlive.castle.ui.components.CastleIconButton
import com.aidenlive.castle.ui.components.CastleNotice
import com.aidenlive.castle.ui.components.CastleWordmark
import com.aidenlive.castle.ui.components.LoadingLine
import com.aidenlive.castle.ui.components.NoticeTone
import com.aidenlive.castle.ui.components.category
import com.aidenlive.castle.ui.components.colors
import com.aidenlive.castle.ui.components.receiverSharedBounds
import com.aidenlive.castle.ui.components.rememberStaggerState
import com.aidenlive.castle.ui.components.staggerIn
import com.aidenlive.castle.ui.theme.CastleColors
import com.aidenlive.castle.ui.theme.CastleThemeExt

/**
 * Cinema Home (docs/design/looks/A-home): dark, lit by content. A large title; the active or
 * last-used TV as a hero card showing what is on it; other TVs as a two-column grid; an
 * ambient glow of the primary in the corner.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun CinemaHome(
    state: HomeUiState,
    pending: PendingShare?,
    actions: HomeActions,
    nowArtwork: ImageBitmap?,
    modifier: Modifier = Modifier,
) {
    val c = CastleThemeExt.colors
    val hero = state.heroRow()
    val others = state.ready.filter { it.id != hero?.id }
    val nearby = state.nearby.filter { it.id != hero?.id }
    val stagger = rememberStaggerState()
    val insets = WindowInsets.safeDrawing.asPaddingValues()
    val ld = LocalLayoutDirection.current
    var pulled by remember { mutableStateOf(false) }
    LaunchedEffect(state.scanning) { if (!state.scanning) pulled = false }
    val mode = state.mode()

    Box(modifier.fillMaxSize().background(c.background)) {
        AmbientGlow(c.primary, Modifier.offset(x = (-120).dp, y = (-160).dp).size(520.dp), alpha = 0.22f)
        PullToRefreshBox(
            isRefreshing = pulled && state.scanning,
            onRefresh = {
                pulled = true
                actions.onRefresh()
            },
            modifier = Modifier.fillMaxSize(),
        ) {
            LazyVerticalGrid(
                columns = GridCells.Fixed(2),
                contentPadding = PaddingValues(
                    start = insets.calculateStartPadding(ld) + 24.dp,
                    end = insets.calculateEndPadding(ld) + 24.dp,
                    top = insets.calculateTopPadding() + 12.dp,
                    bottom = insets.calculateBottomPadding() + 40.dp,
                ),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.fillMaxSize(),
            ) {
                item(key = "header", span = { GridItemSpan(maxLineSpan) }) { CinemaHeader(actions) }
                item(key = "title", span = { GridItemSpan(maxLineSpan) }) {
                    Column(Modifier.padding(top = 16.dp, bottom = 16.dp)) {
                        Text(
                            stringResource(R.string.home_title_cinema), style = CastleThemeExt.style.screenTitle, color = c.text,
                            modifier = Modifier.semantics { heading() },
                        )
                        Text(
                            homeCountLine(state), color = c.textMuted, fontSize = 15.sp,
                            modifier = Modifier.padding(top = 10.dp),
                        )
                    }
                }
                item(key = "notices", span = { GridItemSpan(maxLineSpan) }) { HomeNotices(state, pending, actions) }
                if (mode != HomeMode.LIST) {
                    item(key = "state", span = { GridItemSpan(maxLineSpan) }) { HomeStatePanel(state, actions, Modifier.padding(top = 24.dp)) }
                }
                if (hero != null) {
                    item(key = "hero:${hero.id}", span = { GridItemSpan(maxLineSpan) }) {
                        CinemaHero(hero, state, nowArtwork, actions, Modifier.staggerIn(stagger, hero.id, 0))
                    }
                }
                if (state.nowPlayingOn != null && hero?.state != RowState.PLAYING) {
                    item(key = "now", span = { GridItemSpan(maxLineSpan) }) {
                        CastleNotice(stringResource(R.string.home_now_playing, state.nowPlayingOn), state.playingTitle, NoticeTone.INFO) {
                            CastleButton(stringResource(R.string.home_open_now_playing), actions.onOpenNowPlaying, height = 44.dp)
                        }
                    }
                }
                itemsIndexed(
                    others,
                    key = { _, r -> r.id },
                    span = { i, _ -> GridItemSpan(if (i == others.lastIndex && others.size % 2 == 1) maxLineSpan else 1) },
                ) { i, row ->
                    val wide = i == others.lastIndex && others.size % 2 == 1
                    CinemaTile(row, wide, actions, Modifier.staggerIn(stagger, row.id, i + 1))
                }
                if (nearby.isNotEmpty()) {
                    item(key = "nearby-label", span = { GridItemSpan(maxLineSpan) }) {
                        Caption(stringResource(R.string.home_section_nearby), Modifier.padding(top = 12.dp, bottom = 2.dp), heading = true)
                    }
                    itemsIndexed(nearby, key = { _, r -> r.id }, span = { _, _ -> GridItemSpan(maxLineSpan) }) { i, row ->
                        CinemaTile(row, wide = true, actions, Modifier.staggerIn(stagger, row.id, others.size + i + 1))
                    }
                }
                if (mode == HomeMode.LIST && state.scanning) {
                    item(key = "scanning", span = { GridItemSpan(maxLineSpan) }) {
                        LoadingLine(stringResource(R.string.home_scanning), Modifier.padding(top = 12.dp))
                    }
                }
            }
        }
    }
}

/** "4 screens on your Wi-Fi", or "Looking for TVs…" before any are found. */
@Composable
internal fun homeCountLine(state: HomeUiState): String {
    val n = state.all.size
    return if (n == 0) stringResource(if (state.offline) R.string.offline_title else R.string.home_scanning) else pluralStringResource(R.plurals.home_count, n, n)
}

@Composable
private fun CinemaHeader(actions: HomeActions) {
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth().padding(top = 8.dp)) {
        CastleWordmark()
        Box(Modifier.weight(1f))
        CastleIconButton(painterResource(R.drawable.ic_refresh), stringResource(R.string.home_refresh), actions.onRefresh)
        CastleIconButton(painterResource(R.drawable.ic_add), stringResource(R.string.home_add_by_address), actions.onAddByAddress)
        CastleIconButton(painterResource(R.drawable.ic_settings), stringResource(R.string.settings), actions.onSettings)
    }
}

/**
 * The hero: what is on the TV (its artwork, or generated artwork) over a 150 dp band, the
 * TV's name, and one button: Open when something is playing, else the TV's action. A
 * primary rim and a coloured glow beneath it.
 */
@Composable
private fun CinemaHero(row: ReceiverRowUi, state: HomeUiState, nowArtwork: ImageBitmap?, actions: HomeActions, modifier: Modifier = Modifier) {
    val c = CastleThemeExt.colors
    val style = CastleThemeExt.style
    val shape = RoundedCornerShape(style.heroRadius)
    val playing = row.state == RowState.PLAYING
    val description = rowDescription(row)
    val openLabel = stringResource(R.string.home_open_now_playing)
    val caption = when {
        playing && state.playingTitle != null -> stringResource(R.string.home_now_showing, state.playingTitle)
        playing -> stringResource(R.string.state_playing)
        else -> stringResource(R.string.home_hero_caption, stringResource(kindLabel(row.kind)), rowStateText(row.state))
    }
    Box(
        modifier
            .receiverSharedBounds(row.id)
            .fillMaxWidth()
            .shadow(24.dp, shape, ambientColor = c.primary, spotColor = c.primary)
            .clip(shape)
            .background(c.surface)
            .border(1.5.dp, c.primary, shape)
            .clearAndSetSemantics {
                contentDescription = if (playing && state.playingTitle != null) "$description. $caption" else description
                role = Role.Button
                onClick { actions.onRow(row); true }
                if (playing) customActions = listOf(CustomAccessibilityAction(openLabel) { actions.onOpenNowPlaying(); true })
            },
    ) {
        CastleCard(onClick = { actions.onRow(row) }, shape = shape, color = Color.Transparent, border = null) {
            Column {
                Box(Modifier.fillMaxWidth().height(150.dp)) {
                    Artwork(
                        bitmap = if (playing) nowArtwork else null,
                        seed = if (playing) state.playingItemId ?: row.id else row.id,
                        modifier = Modifier.fillMaxSize(),
                    )
                    Box(
                        Modifier
                            .fillMaxSize()
                            .background(Brush.verticalGradient(0.4f to c.surface.copy(alpha = 0f), 1f to c.surface)),
                    )
                    Box(
                        Modifier
                            .padding(start = 18.dp, top = 16.dp)
                            .clip(RoundedCornerShape(12.dp))
                            .background(c.overlay)
                            .padding(horizontal = 10.dp, vertical = 6.dp),
                    ) {
                        Caption(caption, color = CastleColors.dark.text)
                    }
                }
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    modifier = Modifier.padding(start = 20.dp, end = 16.dp, top = 12.dp, bottom = 16.dp),
                ) {
                    Column(Modifier.weight(1f)) {
                        Text(row.name, color = c.text, fontSize = 20.sp, fontWeight = FontWeight(500), letterSpacing = (-0.015).em, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        Text(
                            stringResource(R.string.home_kind_state, stringResource(kindLabel(row.kind)), rowStateText(row.state)),
                            color = c.textMuted, fontSize = 14.sp, modifier = Modifier.padding(top = 2.dp),
                        )
                    }
                    if (playing) {
                        CastleButton(openLabel, actions.onOpenNowPlaying, height = 40.dp)
                    } else {
                        CastleButton(rowActionText(row.state), { actions.onRow(row) }, height = 40.dp)
                    }
                }
            }
        }
    }
}

/**
 * A TV in the grid: its category-coloured glyph above the name (square tile), or in a row
 * with its state on the right ([wide], for the odd one out and for TVs that need setup).
 */
@Composable
private fun CinemaTile(row: ReceiverRowUi, wide: Boolean, actions: HomeActions, modifier: Modifier = Modifier) {
    val c = CastleThemeExt.colors
    val tint = row.kind.category().colors(c).content
    val description = rowDescription(row)
    CastleCard(
        onClick = { actions.onRow(row) },
        modifier = modifier
            .receiverSharedBounds(row.id)
            .fillMaxWidth()
            .clearAndSetSemantics {
                contentDescription = description
                role = Role.Button
                onClick { actions.onRow(row); true }
            },
    ) {
        val name: @Composable () -> Unit = {
            Column {
                Text(row.name, color = if (row.usable) c.text else c.textSecondary, fontSize = 16.sp, fontWeight = FontWeight(500), maxLines = 2, overflow = TextOverflow.Ellipsis)
                Text(stringResource(kindLabel(row.kind)), color = c.textMuted, fontSize = 13.sp, modifier = Modifier.padding(top = 2.dp))
            }
        }
        if (wide) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp), modifier = Modifier.padding(18.dp)) {
                Icon(painterResource(kindIcon(row.kind)), contentDescription = null, tint = tint, modifier = Modifier.size(28.dp))
                Box(Modifier.weight(1f)) { name() }
                Text(rowStateText(row.state), color = if (row.usable) c.successText else c.textMuted, fontSize = 13.sp)
            }
        } else {
            Column(verticalArrangement = Arrangement.spacedBy(22.dp), modifier = Modifier.padding(18.dp)) {
                Icon(painterResource(kindIcon(row.kind)), contentDescription = null, tint = tint, modifier = Modifier.size(28.dp))
                name()
            }
        }
    }
}
