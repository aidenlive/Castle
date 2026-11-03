package com.aidenlive.castle.ui.nowplaying

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RadioButton
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.aidenlive.castle.R
import com.aidenlive.castle.core.crp.RepeatMode
import com.aidenlive.castle.ui.theme.CastleSpace

@Composable
fun QueueSheet(vm: NowPlayingViewModel) {
    val state by vm.state.collectAsStateWithLifecycle()
    QueueContent(state, vm::jump, vm::remove, vm::move, vm::setRepeat)
}

/** Reorder by Move up / Move down buttons: accessible without drag gestures. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun QueueContent(
    state: NowPlayingUi,
    onJump: (String) -> Unit,
    onRemove: (String) -> Unit,
    onMove: (String, Int) -> Unit,
    onRepeat: (RepeatMode) -> Unit,
) {
    Column(Modifier.padding(bottom = CastleSpace.s6)) {
        Text(stringResource(R.string.queue_title), style = MaterialTheme.typography.headlineSmall, modifier = Modifier.padding(horizontal = CastleSpace.s5))
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(horizontal = CastleSpace.s5, vertical = CastleSpace.s3)) {
            Text(stringResource(R.string.queue_repeat), style = MaterialTheme.typography.labelLarge, modifier = Modifier.padding(end = CastleSpace.s3))
            val modes = listOf(RepeatMode.OFF to R.string.repeat_off, RepeatMode.ONE to R.string.repeat_one, RepeatMode.ALL to R.string.repeat_all)
            SingleChoiceSegmentedButtonRow {
                modes.forEachIndexed { i, (mode, label) ->
                    SegmentedButton(
                        selected = state.repeat == mode,
                        onClick = { onRepeat(mode) },
                        shape = SegmentedButtonDefaults.itemShape(i, modes.size),
                    ) { Text(stringResource(label)) }
                }
            }
        }
        if (state.queue.isEmpty()) {
            Text(stringResource(R.string.queue_empty), modifier = Modifier.padding(CastleSpace.s5))
            return@Column
        }
        val nowLabel = stringResource(R.string.queue_now)
        LazyColumn(Modifier.heightIn(max = 520.dp)) {
            itemsIndexed(state.queue, key = { _, q -> q.id }) { i, q ->
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = 56.dp)
                        .clickable(role = Role.Button) { onJump(q.id) }
                        .semantics { if (q.current) stateDescription = nowLabel }
                        .padding(start = CastleSpace.s5, end = CastleSpace.s2),
                ) {
                    Column(Modifier.weight(1f)) {
                        Text(
                            q.title, maxLines = 2, overflow = TextOverflow.Ellipsis,
                            style = MaterialTheme.typography.bodyLarge,
                            fontWeight = if (q.current) FontWeight.SemiBold else null,
                            color = if (q.current) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurface,
                        )
                        if (q.current) Text(nowLabel, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.primary)
                    }
                    IconButton(onClick = { onMove(q.id, i - 1) }, enabled = i > 0) {
                        Icon(Icons.Filled.KeyboardArrowUp, contentDescription = stringResource(R.string.queue_up, q.title))
                    }
                    IconButton(onClick = { onMove(q.id, i + 1) }, enabled = i < state.queue.size - 1) {
                        Icon(Icons.Filled.KeyboardArrowDown, contentDescription = stringResource(R.string.queue_down, q.title))
                    }
                    IconButton(onClick = { onRemove(q.id) }) {
                        Icon(Icons.Filled.Delete, contentDescription = stringResource(R.string.queue_remove, q.title))
                    }
                }
            }
        }
    }
}

@Composable
fun SubtitlesSheet(vm: NowPlayingViewModel, onDone: () -> Unit) {
    val state by vm.state.collectAsStateWithLifecycle()
    val options = listOf<Pair<String?, String>>(null to stringResource(R.string.subs_off)) + state.textTracks.map { it.id to (it.label ?: it.language) }
    Column(Modifier.padding(bottom = CastleSpace.s6).selectableGroup(), verticalArrangement = Arrangement.spacedBy(CastleSpace.s1)) {
        Text(stringResource(R.string.subs_title), style = MaterialTheme.typography.headlineSmall, modifier = Modifier.padding(horizontal = CastleSpace.s5))
        for ((id, label) in options) {
            val selected = state.textTrackId == id
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 56.dp)
                    .selectable(selected = selected, role = Role.RadioButton) { vm.setTextTrack(id); onDone() }
                    .semantics { this.selected = selected }
                    .padding(horizontal = CastleSpace.s5),
            ) {
                RadioButton(selected = selected, onClick = null)
                Text(label, style = MaterialTheme.typography.bodyLarge, modifier = Modifier.padding(start = CastleSpace.s3))
            }
        }
    }
}
