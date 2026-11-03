package com.aidenlive.castle.ui.home

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleStartEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.aidenlive.castle.R
import com.aidenlive.castle.data.permission.LocalNetworkAccess
import com.aidenlive.castle.ui.PendingShare
import com.aidenlive.castle.ui.common.KindTile
import com.aidenlive.castle.ui.common.Notice
import com.aidenlive.castle.ui.common.NoticeTone
import com.aidenlive.castle.ui.common.Pill
import com.aidenlive.castle.ui.common.SectionLabel
import com.aidenlive.castle.ui.common.kindLabel
import com.aidenlive.castle.ui.theme.CastleSpace
import com.aidenlive.castle.ui.theme.CastleThemeExt

/** Stateful entry: wires the ViewModel and lifecycle. */
@Composable
fun HomeRoute(
    vm: HomeViewModel,
    pending: PendingShare?,
    onRow: (ReceiverRowUi, RowAction) -> Unit,
    onAddByAddress: () -> Unit,
    onSettings: () -> Unit,
    onOpenNowPlaying: () -> Unit,
    onClearPending: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val state by vm.state.collectAsStateWithLifecycle()
    LifecycleStartEffect(Unit) {
        vm.onVisible()
        onStopOrDispose { vm.onHidden() }
    }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { vm.onLanPermissionResult(it) }
    val context = LocalContext.current
    HomeScreen(
        state = state,
        pending = pending,
        onRefresh = vm::refresh,
        onRow = { onRow(it, vm.actionFor(it)) },
        onAddByAddress = onAddByAddress,
        onSettings = onSettings,
        onOpenNowPlaying = onOpenNowPlaying,
        onClearPending = onClearPending,
        onAllowLan = { permission.launch(LocalNetworkAccess.PERMISSION) },
        onOpenAppSettings = {
            context.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null)))
        },
        onOpenWifi = {
            val i = if (Build.VERSION.SDK_INT >= 29) Intent(Settings.Panel.ACTION_WIFI) else Intent(Settings.ACTION_WIFI_SETTINGS)
            context.startActivity(i)
        },
        modifier = modifier,
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HomeScreen(
    state: HomeUiState,
    pending: PendingShare?,
    onRefresh: () -> Unit,
    onRow: (ReceiverRowUi) -> Unit,
    onAddByAddress: () -> Unit,
    onSettings: () -> Unit,
    onOpenNowPlaying: () -> Unit,
    onClearPending: () -> Unit,
    onAllowLan: () -> Unit,
    onOpenAppSettings: () -> Unit,
    onOpenWifi: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Scaffold(
        modifier = modifier,
        topBar = {
            TopAppBar(
                title = { Text(stringResource(R.string.app_name), style = MaterialTheme.typography.headlineMedium) },
                actions = {
                    IconButton(onClick = onRefresh) { Icon(Icons.Filled.Refresh, contentDescription = stringResource(R.string.home_refresh)) }
                    IconButton(onClick = onAddByAddress) { Icon(Icons.Filled.Add, contentDescription = stringResource(R.string.home_add_by_address)) }
                    IconButton(onClick = onSettings) { Icon(Icons.Filled.Settings, contentDescription = stringResource(R.string.settings)) }
                },
                colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.background),
            )
        },
        containerColor = MaterialTheme.colorScheme.background,
    ) { padding ->
        PullToRefreshBox(
            isRefreshing = state.scanning,
            onRefresh = onRefresh,
            modifier = Modifier.padding(padding).fillMaxSize(),
        ) {
            LazyColumn(
                contentPadding = PaddingValues(bottom = CastleSpace.s8),
                modifier = Modifier.fillMaxSize(),
            ) {
                state.nowPlayingOn?.let { name ->
                    item(key = "now") {
                        Notice(
                            title = stringResource(R.string.home_now_playing, name),
                            body = null,
                            tone = NoticeTone.INFO,
                            modifier = Modifier.padding(horizontal = CastleSpace.s4, vertical = CastleSpace.s2),
                        ) { Button(onClick = onOpenNowPlaying) { Text(stringResource(R.string.home_open_now_playing)) } }
                    }
                }
                pending?.let { p ->
                    item(key = "pending") {
                        val title = when (p) {
                            is PendingShare.Files -> pluralStringResource(R.plurals.home_share_pending, p.uris.size, p.uris.size)
                            is PendingShare.Link -> stringResource(R.string.home_share_link_pending)
                        }
                        Notice(title, (p as? PendingShare.Link)?.url, NoticeTone.NEUTRAL, Modifier.padding(horizontal = CastleSpace.s4, vertical = CastleSpace.s2)) {
                            TextButton(onClick = onClearPending) { Text(stringResource(R.string.cancel)) }
                        }
                    }
                }
                if (state.offline) {
                    item(key = "offline") {
                        Notice(
                            stringResource(R.string.offline_title), stringResource(R.string.offline_body), NoticeTone.WARNING,
                            Modifier.padding(horizontal = CastleSpace.s4, vertical = CastleSpace.s2),
                        ) { Button(onClick = onOpenWifi) { Text(stringResource(R.string.offline_action)) } }
                    }
                }
                when (state.lan) {
                    LocalNetworkAccess.State.NEEDS_REQUEST -> item(key = "lan") {
                        Notice(
                            stringResource(R.string.lan_title), stringResource(R.string.lan_body), NoticeTone.INFO,
                            Modifier.padding(horizontal = CastleSpace.s4, vertical = CastleSpace.s2),
                        ) { Button(onClick = onAllowLan) { Text(stringResource(R.string.lan_allow)) } }
                    }
                    LocalNetworkAccess.State.DENIED -> item(key = "lan") {
                        Notice(
                            stringResource(R.string.lan_title), stringResource(R.string.lan_denied_body), NoticeTone.WARNING,
                            Modifier.padding(horizontal = CastleSpace.s4, vertical = CastleSpace.s2),
                        ) {
                            Button(onClick = onOpenAppSettings) { Text(stringResource(R.string.settings)) }
                            TextButton(onClick = onAllowLan) { Text(stringResource(R.string.lan_allow)) }
                        }
                    }
                    else -> Unit
                }
                if (state.ready.isNotEmpty()) {
                    item(key = "h-ready") { SectionLabel(stringResource(R.string.home_section_ready)) }
                    items(state.ready, key = { it.id }) { ReceiverRow(it, onRow) }
                }
                if (state.nearby.isNotEmpty()) {
                    item(key = "h-nearby") { SectionLabel(stringResource(R.string.home_section_nearby)) }
                    items(state.nearby, key = { it.id }) { ReceiverRow(it, onRow) }
                }
                if (state.scanning && state.ready.isEmpty() && state.nearby.isEmpty()) {
                    item(key = "scanning") { Scanning() }
                }
                if (state.showEmpty) {
                    item(key = "empty") { EmptyState(state.emptyCauses, onRefresh, onAddByAddress) }
                } else if (!state.scanning || state.ready.isNotEmpty() || state.nearby.isNotEmpty()) {
                    item(key = "add") {
                        OutlinedButton(
                            onClick = onAddByAddress,
                            modifier = Modifier.padding(horizontal = CastleSpace.s4, vertical = CastleSpace.s4).heightIn(min = 48.dp),
                        ) { Text(stringResource(R.string.home_add_by_address)) }
                    }
                }
            }
        }
    }
}

@Composable
private fun Scanning() {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier
            .padding(CastleSpace.s5)
            .semantics { liveRegion = LiveRegionMode.Polite },
    ) {
        CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
        Spacer(Modifier.width(CastleSpace.s3))
        Text(stringResource(R.string.home_scanning), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
fun ReceiverRow(row: ReceiverRowUi, onRowClick: (ReceiverRowUi) -> Unit, modifier: Modifier = Modifier) {
    val c = CastleThemeExt.colors
    val kind = stringResource(kindLabel(row.kind))
    val (stateText, bg, fg) = when (row.state) {
        RowState.READY -> Triple(stringResource(R.string.state_ready), c.successSurface, c.success)
        RowState.PAIRED -> Triple(stringResource(R.string.state_paired), c.successSurface, c.success)
        RowState.PLAYING -> Triple(stringResource(R.string.state_playing), c.infoSurface, c.info)
        RowState.NEEDS_PAIRING -> Triple(stringResource(R.string.state_needs_pairing), c.surface3, c.onSurface2)
        RowState.NEEDS_CHANNEL -> Triple(stringResource(R.string.state_needs_channel), c.warningSurface, c.warning)
        RowState.UNSUPPORTED -> Triple(stringResource(R.string.state_unsupported), c.surface3, c.onSurface3)
    }
    val description = stringResource(R.string.receiver_row_description, row.name, kind, stateText)
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = modifier
            .fillMaxWidth()
            .heightIn(min = 64.dp)
            .clickable(role = Role.Button) { onRowClick(row) }
            .clearAndSetSemantics {
                contentDescription = description
                role = Role.Button
                onClick { onRowClick(row); true }
            }
            .padding(horizontal = CastleSpace.s4, vertical = CastleSpace.s2),
    ) {
        KindTile(row.kind)
        Column(Modifier.weight(1f).padding(horizontal = CastleSpace.s3)) {
            Text(row.name, style = MaterialTheme.typography.titleMedium, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(kind, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Pill(stateText, bg, fg)
    }
}

@Composable
private fun EmptyState(causes: List<Int>, onRetry: () -> Unit, onAdd: () -> Unit) {
    Column(Modifier.padding(CastleSpace.s5), verticalArrangement = Arrangement.spacedBy(CastleSpace.s3)) {
        Text(stringResource(R.string.empty_title), style = MaterialTheme.typography.headlineSmall)
        Text(stringResource(R.string.empty_body), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        causes.forEachIndexed { i, res ->
            Row {
                Text("${i + 1}.", style = MaterialTheme.typography.bodyMedium, modifier = Modifier.width(CastleSpace.s6))
                Text(stringResource(res), style = MaterialTheme.typography.bodyMedium)
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(CastleSpace.s2)) {
            Button(onClick = onRetry, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.retry)) }
            OutlinedButton(onClick = onAdd, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.home_add_by_address)) }
        }
    }
}
