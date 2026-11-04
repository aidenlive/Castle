package com.aidenlive.castle.ui.home

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.selection.selectable
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import com.aidenlive.castle.R
import com.aidenlive.castle.ui.PendingShare
import com.aidenlive.castle.ui.common.kindLabel
import com.aidenlive.castle.ui.components.ButtonKind
import com.aidenlive.castle.ui.components.CastleButton
import com.aidenlive.castle.ui.components.CastleIconButton
import com.aidenlive.castle.ui.components.CastleNotice
import com.aidenlive.castle.ui.components.CastleWordmark
import com.aidenlive.castle.ui.components.CategoryBadge
import com.aidenlive.castle.ui.components.Hairline
import com.aidenlive.castle.ui.components.LoadingLine
import com.aidenlive.castle.ui.components.NoticeTone
import com.aidenlive.castle.ui.components.NumberCell
import com.aidenlive.castle.ui.components.category
import com.aidenlive.castle.ui.components.receiverSharedBounds
import com.aidenlive.castle.ui.components.rememberStaggerState
import com.aidenlive.castle.ui.components.staggerIn
import com.aidenlive.castle.ui.theme.CastleThemeExt

/**
 * Gallery Home (docs/design/looks/C-home): Neue at full strength. A huge "Screens" title,
 * numbered rows between hairlines with category badges, and one primary Cast button for the
 * chosen row. Tapping a row chooses it; tapping the chosen row again casts.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun GalleryHome(state: HomeUiState, pending: PendingShare?, actions: HomeActions, modifier: Modifier = Modifier) {
    val c = CastleThemeExt.colors
    val mode = state.mode()
    val all = state.all
    var selectedId by rememberSaveable { mutableStateOf<String?>(null) }
    val selected = all.firstOrNull { it.id == selectedId } ?: state.heroRow() ?: all.firstOrNull()
    val stagger = rememberStaggerState()
    var pulled by remember { mutableStateOf(false) }
    LaunchedEffect(state.scanning) { if (!state.scanning) pulled = false }

    Column(modifier.fillMaxSize().background(c.background).windowInsetsPadding(WindowInsets.safeDrawing)) {
        PullToRefreshBox(
            isRefreshing = pulled && state.scanning,
            onRefresh = {
                pulled = true
                actions.onRefresh()
            },
            modifier = Modifier.weight(1f).fillMaxWidth(),
        ) {
            LazyColumn(
                contentPadding = PaddingValues(start = 24.dp, end = 24.dp, top = 8.dp, bottom = 24.dp),
                modifier = Modifier.fillMaxSize(),
            ) {
                item(key = "header") {
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth().padding(top = 8.dp)) {
                        CastleWordmark(markSize = 28.dp)
                        Box(Modifier.weight(1f))
                        CastleIconButton(painterResource(R.drawable.ic_refresh), stringResource(R.string.home_refresh), actions.onRefresh)
                        CastleIconButton(painterResource(R.drawable.ic_settings), stringResource(R.string.settings), actions.onSettings)
                    }
                }
                item(key = "title") {
                    Column(Modifier.padding(top = 40.dp)) {
                        Text(
                            stringResource(R.string.gallery_title), style = CastleThemeExt.style.screenTitle, color = c.text,
                            modifier = Modifier.semantics { heading() },
                        )
                        Text(homeCountLine(state), color = c.textSecondary, fontSize = 15.sp, modifier = Modifier.padding(top = 14.dp))
                    }
                }
                item(key = "notices") { HomeNotices(state, pending, actions, Modifier.padding(top = 24.dp)) }
                // The playing TV's row says "now showing" and the main button opens it; a notice only when that TV isn't listed.
                if (state.nowPlayingOn != null && all.none { it.state == RowState.PLAYING }) {
                    item(key = "now") {
                        CastleNotice(stringResource(R.string.home_now_playing, state.nowPlayingOn), state.playingTitle, NoticeTone.INFO, Modifier.padding(top = 16.dp)) {
                            CastleButton(stringResource(R.string.home_open_now_playing), actions.onOpenNowPlaying, kind = ButtonKind.SECONDARY, height = 44.dp)
                        }
                    }
                }
                if (mode != HomeMode.LIST) {
                    item(key = "state") { HomeStatePanel(state, actions, Modifier.padding(top = 32.dp)) }
                } else {
                    item(key = "rule") { Hairline(Modifier.padding(top = 32.dp)) }
                    itemsIndexed(all, key = { _, r -> r.id }) { i, row ->
                        GalleryRow(
                            number = i + 1,
                            row = row,
                            selected = row.id == selected?.id,
                            playingTitle = if (row.state == RowState.PLAYING) state.playingTitle else null,
                            onTap = { if (row.id == selected?.id) { actions.onRow(row) } else { selectedId = row.id } },
                            modifier = Modifier.staggerIn(stagger, row.id, i),
                        )
                    }
                    if (state.scanning) {
                        item(key = "scanning") { LoadingLine(stringResource(R.string.home_scanning), Modifier.padding(top = 20.dp)) }
                    }
                }
            }
        }
        if (mode == HomeMode.LIST && selected != null) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.fillMaxWidth().padding(horizontal = 24.dp).padding(top = 8.dp, bottom = 16.dp),
            ) {
                if (selected.state == RowState.PLAYING) {
                    CastleButton(stringResource(R.string.home_open_now_playing), actions.onOpenNowPlaying, Modifier.weight(1f))
                } else {
                    CastleButton(
                        rowActionText(selected.state), { actions.onRow(selected) }, Modifier.weight(1f),
                        contentDescription = stringResource(R.string.action_on, rowActionText(selected.state), selected.name),
                    )
                }
                CastleButton(
                    stringResource(R.string.home_add_short), actions.onAddByAddress, kind = ButtonKind.SECONDARY,
                    contentDescription = stringResource(R.string.home_add_by_address),
                )
            }
        }
    }
}

/** "01  Living Room / Roku Ultra · now showing Beach, July  [Roku]" over a hairline. */
@Composable
private fun GalleryRow(
    number: Int,
    row: ReceiverRowUi,
    selected: Boolean,
    playingTitle: String?,
    onTap: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = CastleThemeExt.colors
    val description = rowDescription(row)
    val kind = stringResource(kindLabel(row.kind))
    Column(
        modifier
            .receiverSharedBounds(row.id)
            .fillMaxWidth()
            .selectable(selected = selected, role = Role.RadioButton, onClick = onTap)
            .clearAndSetSemantics {
                contentDescription = description
                role = Role.RadioButton
                this.selected = selected
                this.onClick { onTap(); true }
            },
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
            modifier = Modifier.padding(vertical = 20.dp),
        ) {
            NumberCell(number, selected = selected)
            Column(Modifier.weight(1f)) {
                Text(
                    row.name,
                    color = if (row.usable) c.text else c.textMuted,
                    fontSize = 22.sp,
                    fontWeight = FontWeight(500),
                    letterSpacing = (-0.015).em,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    when {
                        playingTitle != null -> stringResource(R.string.home_kind_now_showing, kind, playingTitle)
                        else -> stringResource(R.string.home_kind_state, kind, rowStateText(row.state))
                    },
                    color = if (row.usable) c.textSecondary else c.textMuted,
                    fontSize = 14.sp,
                    modifier = Modifier.padding(top = 2.dp),
                )
            }
            CategoryBadge(row.kind.category())
        }
        Hairline()
    }
}
