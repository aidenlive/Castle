package com.aidenlive.castle.ui.home

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleStartEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.aidenlive.castle.R
import com.aidenlive.castle.data.permission.LocalNetworkAccess
import com.aidenlive.castle.data.settings.Look
import com.aidenlive.castle.ui.PendingShare
import com.aidenlive.castle.ui.common.kindLabel
import com.aidenlive.castle.ui.components.ButtonKind
import com.aidenlive.castle.ui.components.CastleButton
import com.aidenlive.castle.ui.components.CastleNotice
import com.aidenlive.castle.ui.components.NoticeTone
import com.aidenlive.castle.ui.components.StateArt
import com.aidenlive.castle.ui.components.StatePanel
import com.aidenlive.castle.ui.theme.LocalLook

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
    nowArtwork: ImageBitmap? = null,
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
        onRow = { row ->
            val action = vm.actionFor(row)
            if (action == RowAction.PICK_MEDIA) vm.onChosen(row)
            onRow(row, action)
        },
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
        nowArtwork = nowArtwork,
    )
}

/** Everything a Home can ask for; shared by the three looks. */
@Immutable
class HomeActions(
    val onRefresh: () -> Unit,
    val onRow: (ReceiverRowUi) -> Unit,
    val onAddByAddress: () -> Unit,
    val onSettings: () -> Unit,
    val onOpenNowPlaying: () -> Unit,
    val onClearPending: () -> Unit,
    val onAllowLan: () -> Unit,
    val onOpenAppSettings: () -> Unit,
    val onOpenWifi: () -> Unit,
)

/**
 * Home, "choose a screen": one implementation per look (ADR 0013), the same state and
 * actions for all. [nowArtwork] is the artwork of what is playing, when there is one.
 */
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
    nowArtwork: ImageBitmap? = null,
) {
    val actions = HomeActions(onRefresh, onRow, onAddByAddress, onSettings, onOpenNowPlaying, onClearPending, onAllowLan, onOpenAppSettings, onOpenWifi)
    when (LocalLook.current) {
        Look.CINEMA -> CinemaHome(state, pending, actions, nowArtwork, modifier)
        Look.SIGNAL -> SignalHome(state, pending, actions, modifier)
        Look.GALLERY -> GalleryHome(state, pending, actions, modifier)
    }
}

/** What the main area of Home shows. */
enum class HomeMode { LIST, DISCOVERING, EMPTY, OFFLINE }

fun HomeUiState.mode(): HomeMode = when {
    offline -> HomeMode.OFFLINE
    all.isNotEmpty() -> HomeMode.LIST
    showEmpty -> HomeMode.EMPTY
    else -> HomeMode.DISCOVERING
}

/** The TV for Cinema's hero card and the default selection elsewhere: the one playing, else the last chosen, else the first ready. */
fun HomeUiState.heroRow(): ReceiverRowUi? =
    all.firstOrNull { it.id == playingReceiverId }
        ?: ready.firstOrNull { it.id == lastReceiverId }
        ?: ready.firstOrNull()
        ?: nearby.firstOrNull { it.id == lastReceiverId }

@Composable
fun rowStateText(state: RowState): String = stringResource(
    when (state) {
        RowState.READY -> R.string.state_ready
        RowState.PAIRED -> R.string.state_paired
        RowState.PLAYING -> R.string.state_playing
        RowState.NEEDS_PAIRING -> R.string.state_needs_pairing
        RowState.NEEDS_CHANNEL -> R.string.state_needs_channel
        RowState.UNSUPPORTED -> R.string.state_unsupported
    },
)

/** The verb on a TV's main button: Cast, Pair, Open Castle, or Why for AirPlay-only TVs. */
@Composable
fun rowActionText(state: RowState): String = stringResource(
    when (state) {
        RowState.READY, RowState.PAIRED, RowState.PLAYING -> R.string.action_cast
        RowState.NEEDS_PAIRING -> R.string.action_pair
        RowState.NEEDS_CHANNEL -> R.string.action_open_channel
        RowState.UNSUPPORTED -> R.string.action_why
    },
)

/** "Living Room, Roku, Paired": what TalkBack reads for a TV in every look. */
@Composable
fun rowDescription(row: ReceiverRowUi): String =
    stringResource(R.string.receiver_row_description, row.name, stringResource(kindLabel(row.kind)), rowStateText(row.state))

/** Whether a TV can take media now (as opposed to needing pairing or a channel first). */
val ReceiverRowUi.usable: Boolean get() = state == RowState.READY || state == RowState.PAIRED || state == RowState.PLAYING

/** Notices every Home shows above its TVs: a pending share and local network access. */
@Composable
fun HomeNotices(state: HomeUiState, pending: PendingShare?, actions: HomeActions, modifier: Modifier = Modifier) {
    val hasPending = pending != null
    val lanNeeded = state.lan == LocalNetworkAccess.State.NEEDS_REQUEST || state.lan == LocalNetworkAccess.State.DENIED
    if (!hasPending && !lanNeeded) return
    Column(modifier, verticalArrangement = Arrangement.spacedBy(12.dp)) {
        pending?.let { p ->
            val title = when (p) {
                is PendingShare.Files -> pluralStringResource(R.plurals.home_share_pending, p.uris.size, p.uris.size)
                is PendingShare.Link -> stringResource(R.string.home_share_link_pending)
            }
            CastleNotice(title, (p as? PendingShare.Link)?.url, NoticeTone.INFO) {
                CastleButton(stringResource(R.string.cancel), actions.onClearPending, kind = ButtonKind.SECONDARY, height = 44.dp)
            }
        }
        when (state.lan) {
            LocalNetworkAccess.State.NEEDS_REQUEST -> CastleNotice(stringResource(R.string.lan_title), stringResource(R.string.lan_body), NoticeTone.INFO) {
                CastleButton(stringResource(R.string.lan_allow), actions.onAllowLan, height = 44.dp)
            }
            LocalNetworkAccess.State.DENIED -> CastleNotice(stringResource(R.string.lan_title), stringResource(R.string.lan_denied_body), NoticeTone.WARNING) {
                CastleButton(stringResource(R.string.settings), actions.onOpenAppSettings, height = 44.dp)
                CastleButton(stringResource(R.string.lan_allow), actions.onAllowLan, kind = ButtonKind.SECONDARY, height = 44.dp)
            }
            else -> Unit
        }
    }
}

/** The designed main state when there are no TVs to show: offline, empty or still looking. */
@Composable
fun HomeStatePanel(state: HomeUiState, actions: HomeActions, modifier: Modifier = Modifier) {
    when (state.mode()) {
        HomeMode.OFFLINE -> StatePanel(
            art = StateArt.NO_WIFI,
            title = stringResource(R.string.offline_title),
            body = stringResource(R.string.offline_body),
            modifier = modifier,
        ) {
            CastleButton(stringResource(R.string.offline_action), actions.onOpenWifi)
        }
        HomeMode.EMPTY -> StatePanel(
            art = if (state.lan == LocalNetworkAccess.State.DENIED) StateArt.PERMISSION else StateArt.EMPTY,
            title = stringResource(R.string.empty_title),
            body = stringResource(R.string.empty_body),
            causes = state.emptyCauses.map { stringResource(it) },
            modifier = modifier,
        ) {
            CastleButton(stringResource(R.string.retry), actions.onRefresh)
            CastleButton(stringResource(R.string.home_add_by_address), actions.onAddByAddress, kind = ButtonKind.SECONDARY)
        }
        HomeMode.DISCOVERING -> StatePanel(
            art = StateArt.SEARCHING,
            title = stringResource(R.string.home_scanning),
            body = stringResource(R.string.home_scanning_body),
            modifier = modifier,
        )
        HomeMode.LIST -> Unit
    }
}
