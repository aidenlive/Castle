package com.aidenlive.castle.ui.nowplaying

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.aidenlive.castle.R
import com.aidenlive.castle.core.crp.RepeatMode
import com.aidenlive.castle.ui.components.Caption
import com.aidenlive.castle.ui.components.CastleChip
import com.aidenlive.castle.ui.components.CastleIconButton
import com.aidenlive.castle.ui.components.GeneratedArtwork
import com.aidenlive.castle.ui.components.Hairline
import com.aidenlive.castle.ui.components.SheetTitle
import com.aidenlive.castle.ui.theme.CastleThemeExt
import com.aidenlive.castle.ui.theme.ControlStyle

@Composable
fun QueueSheet(vm: NowPlayingViewModel) {
    val state by vm.state.collectAsStateWithLifecycle()
    QueueContent(state, vm::jump, vm::remove, vm::move, vm::setRepeat)
}

/**
 * Queue sheet content (inside CastleSheet). Reorder by Move up / Move down buttons, so it
 * works without drag gestures; tap a row to play it.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun QueueContent(
    state: NowPlayingUi,
    onJump: (String) -> Unit,
    onRemove: (String) -> Unit,
    onMove: (String, Int) -> Unit,
    onRepeat: (RepeatMode) -> Unit,
) {
    val c = CastleThemeExt.colors
    val style = CastleThemeExt.style
    SheetTitle(stringResource(R.string.queue_title))
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Caption(stringResource(R.string.queue_repeat))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.selectableGroup()) {
            val modes = listOf(RepeatMode.OFF to R.string.repeat_off, RepeatMode.ONE to R.string.repeat_one, RepeatMode.ALL to R.string.repeat_all)
            for ((mode, label) in modes) {
                CastleChip(stringResource(label), selected = state.repeat == mode, onClick = { onRepeat(mode) })
            }
        }
    }
    if (state.queue.isEmpty()) {
        Text(stringResource(R.string.queue_empty), color = c.textSecondary, fontSize = 16.sp, modifier = Modifier.padding(vertical = 12.dp))
        return
    }
    val nowLabel = stringResource(R.string.queue_now)
    LazyColumn(Modifier.heightIn(max = 520.dp)) {
        itemsIndexed(state.queue, key = { _, q -> q.id }) { i, q ->
            Column {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = 64.dp)
                        .clip(RoundedCornerShape(style.tileRadius))
                        .then(if (q.current && !style.hairlines) Modifier.background(c.primarySoft) else Modifier)
                        .clickable(role = Role.Button) { onJump(q.id) }
                        .semantics { if (q.current) stateDescription = nowLabel }
                        .padding(horizontal = 8.dp, vertical = 8.dp),
                ) {
                    GeneratedArtwork(q.id, Modifier.size(44.dp).clip(RoundedCornerShape(style.tileRadius)))
                    Column(Modifier.weight(1f)) {
                        if (q.current) Caption(nowLabel, color = c.primaryText)
                        Text(
                            q.title, maxLines = 2, overflow = TextOverflow.Ellipsis,
                            color = c.text, fontSize = 16.sp,
                            fontWeight = if (q.current) FontWeight(600) else FontWeight(400),
                        )
                    }
                    CastleIconButton(
                        painterResource(R.drawable.ic_arrow_up), stringResource(R.string.queue_up, q.title), { onMove(q.id, i - 1) },
                        enabled = i > 0, size = 40.dp, iconSize = 18.dp, style = ControlStyle.OUTLINE,
                    )
                    CastleIconButton(
                        painterResource(R.drawable.ic_arrow_down), stringResource(R.string.queue_down, q.title), { onMove(q.id, i + 1) },
                        enabled = i < state.queue.size - 1, size = 40.dp, iconSize = 18.dp, style = ControlStyle.OUTLINE,
                    )
                    CastleIconButton(
                        painterResource(R.drawable.ic_trash), stringResource(R.string.queue_remove, q.title), { onRemove(q.id) },
                        size = 40.dp, iconSize = 18.dp, style = ControlStyle.OUTLINE, tint = c.errorText,
                    )
                }
                if (style.hairlines) Hairline()
            }
        }
    }
}

/** Subtitles sheet content: Off and each text track, as a radio list. */
@Composable
fun SubtitlesSheet(vm: NowPlayingViewModel, onDone: () -> Unit) {
    val state by vm.state.collectAsStateWithLifecycle()
    val c = CastleThemeExt.colors
    val options = listOf<Pair<String?, String>>(null to stringResource(R.string.subs_off)) + state.textTracks.map { it.id to (it.label ?: it.language) }
    SheetTitle(stringResource(R.string.subs_title))
    Column(Modifier.selectableGroup()) {
        for ((id, label) in options) {
            val selected = state.textTrackId == id
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 56.dp)
                    .selectable(selected = selected, role = Role.RadioButton) {
                        vm.setTextTrack(id)
                        onDone()
                    }
                    .semantics { this.selected = selected },
            ) {
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .size(22.dp)
                        .border(2.dp, if (selected) c.primary else c.borderStrong, CircleShape),
                ) {
                    if (selected) Box(Modifier.size(10.dp).clip(CircleShape).background(c.primary))
                }
                Text(label, color = c.text, fontSize = 17.sp)
            }
        }
    }
}
