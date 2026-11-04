package com.aidenlive.castle.ui

import androidx.activity.compose.PredictiveBackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.VerticalDivider
import androidx.compose.material3.adaptive.currentWindowAdaptiveInfo
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.window.core.layout.WindowWidthSizeClass
import com.aidenlive.castle.R
import com.aidenlive.castle.data.session.SessionState
import com.aidenlive.castle.ui.common.resolve
import com.aidenlive.castle.ui.findvideo.FindVideoRoute
import com.aidenlive.castle.ui.findvideo.FindVideoViewModel
import com.aidenlive.castle.ui.home.AddAddressSheet
import com.aidenlive.castle.ui.home.HomeRoute
import com.aidenlive.castle.ui.home.HomeViewModel
import com.aidenlive.castle.ui.home.RowAction
import com.aidenlive.castle.ui.nowplaying.NowPlayingRoute
import com.aidenlive.castle.ui.nowplaying.NowPlayingViewModel
import com.aidenlive.castle.ui.nowplaying.QueueSheet
import com.aidenlive.castle.ui.nowplaying.SubtitlesSheet
import com.aidenlive.castle.ui.pairing.PairingSheet
import com.aidenlive.castle.ui.pairing.PairingViewModel
import com.aidenlive.castle.ui.picker.PickerSheet
import com.aidenlive.castle.ui.picker.PickerViewModel
import com.aidenlive.castle.ui.settings.SettingsRoute
import com.aidenlive.castle.ui.settings.SettingsViewModel
import com.aidenlive.castle.ui.theme.CastleSpace
import kotlinx.coroutines.CancellationException

/**
 * Root: one activity, state-driven navigation. Compact width shows one screen at a time;
 * medium and expanded widths (tablets, unfolded foldables) show the device list beside
 * now playing or settings (list-detail).
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CastleApp(appVm: AppViewModel) {
    val nav by appVm.nav.collectAsStateWithLifecycle()
    val homeVm = castleViewModel { HomeViewModel(it.discovery, it.network, it.localNetworkAccess, it.session) }
    val npVm = castleViewModel { NowPlayingViewModel(it.session, it.artwork) }
    val settingsVm = castleViewModel { SettingsViewModel(it.pairingStore, it.pairing, it.settings, it.browserData) }
    val session = castleViewModel { SessionHolder(it.session.state) }
    val sessionState by session.state.collectAsStateWithLifecycle()

    @Suppress("DEPRECATION") // windowWidthSizeClass is the stable API in adaptive 1.1.
    val wide = currentWindowAdaptiveInfo().windowSizeClass.windowWidthSizeClass != WindowWidthSizeClass.COMPACT

    // Predictive back for the screen stack; sheets handle their own back gesture.
    var backProgress by remember { mutableFloatStateOf(0f) }
    PredictiveBackHandler(enabled = nav.sheet == null && nav.stack.size > 1) { events ->
        try {
            events.collect { backProgress = it.progress }
            appVm.back()
        } catch (_: CancellationException) {
        } finally {
            backProgress = 0f
        }
    }

    val snackbar = remember { SnackbarHostState() }
    val message = nav.message?.resolve()
    LaunchedEffect(message) {
        if (message != null) {
            snackbar.showSnackbar(message)
            appVm.messageShown()
        }
    }

    val activeReceiverId = (sessionState as? SessionState.Active)?.receiverId
    val home: @Composable (Modifier) -> Unit = { m ->
        HomeRoute(
            vm = homeVm,
            pending = nav.pending,
            onRow = { row, action ->
                when (action) {
                    RowAction.PICK_MEDIA -> appVm.show(Sheet.Picker(row.id))
                    RowAction.PAIR, RowAction.LAUNCH_CHANNEL -> appVm.show(Sheet.Pair(row.id))
                    RowAction.EXPLAIN_AIRPLAY -> appVm.show(Sheet.Airplay)
                }
            },
            onAddByAddress = { homeVm.resetAddress(); appVm.show(Sheet.AddAddress) },
            onSettings = { appVm.open(Screen.SETTINGS) },
            onOpenNowPlaying = { appVm.open(Screen.NOW_PLAYING) },
            onClearPending = appVm::clearPending,
            modifier = m,
        )
    }
    val nowPlaying: @Composable (Modifier, Boolean) -> Unit = { m, showBack ->
        NowPlayingRoute(
            vm = npVm,
            onBack = if (showBack) ({ appVm.back(); Unit }) else null,
            onQueue = { appVm.show(Sheet.Queue) },
            onSubtitles = { appVm.show(Sheet.Subtitles) },
            onAdd = { activeReceiverId?.let { appVm.show(Sheet.Picker(it, enqueue = true)) } },
            modifier = m,
        )
    }
    val findVideo: @Composable (Modifier) -> Unit = { m ->
        nav.findVideo?.let { req ->
            val vm = castleViewModel(key = "find-${req.nonce}") {
                FindVideoViewModel(req.receiverId, req.pageUrl, req.enqueue, it.discovery, it.mediaResolver, it.session)
            }
            FindVideoRoute(vm, onClose = { appVm.back() }, onStarted = appVm::onCastStarted, modifier = m)
        }
    }
    val topModifier = Modifier.graphicsLayer {
        val s = 1f - 0.08f * backProgress
        scaleX = s
        scaleY = s
    }

    Box(Modifier.fillMaxSize()) {
        if (wide) {
            Row(Modifier.fillMaxSize()) {
                home(Modifier.width(380.dp).fillMaxHeight())
                VerticalDivider()
                Box(Modifier.weight(1f).fillMaxHeight()) {
                    when {
                        nav.screen == Screen.SETTINGS -> SettingsRoute(settingsVm) { appVm.back() }
                        nav.screen == Screen.FIND_VIDEO -> findVideo(Modifier.fillMaxSize())
                        sessionState is SessionState.Active -> nowPlaying(Modifier.fillMaxSize(), false)
                        else -> DetailPlaceholder()
                    }
                }
            }
        } else {
            when (nav.screen) {
                Screen.HOME -> home(Modifier.fillMaxSize())
                Screen.NOW_PLAYING -> nowPlaying(topModifier.fillMaxSize(), true)
                Screen.SETTINGS -> Box(topModifier.fillMaxSize()) { SettingsRoute(settingsVm) { appVm.back() } }
                Screen.FIND_VIDEO -> findVideo(topModifier.fillMaxSize())
            }
        }
        SnackbarHost(snackbar, Modifier.align(Alignment.BottomCenter).padding(CastleSpace.s4))
    }

    nav.sheet?.let { sheet ->
        ModalBottomSheet(
            onDismissRequest = appVm::dismissSheet,
            sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        ) {
            when (sheet) {
                Sheet.AddAddress -> {
                    val st by homeVm.address.collectAsStateWithLifecycle()
                    AddAddressSheet(st, homeVm::addByAddress) { appVm.dismissSheet() }
                }
                is Sheet.Pair -> {
                    val vm = castleViewModel(key = "pair-${sheet.nonce}") { PairingViewModel(sheet.receiverId, sheet.link, it.discovery, it.pairing) }
                    PairingSheet(vm, onDone = { id -> appVm.show(Sheet.Picker(id)) }, onCancel = appVm::dismissSheet)
                }
                is Sheet.Picker -> {
                    val vm = castleViewModel(key = "picker-${sheet.nonce}") {
                        PickerViewModel(sheet.receiverId, sheet.enqueue, it.discovery, it.mediaResolver, it.session, it.settings)
                    }
                    PickerSheet(
                        vm, if (sheet.enqueue) null else nav.pending,
                        onStarted = appVm::onCastStarted,
                        onCancel = appVm::dismissSheet,
                        onFindVideo = { url -> appVm.openFindVideo(sheet.receiverId, url, sheet.enqueue) },
                    )
                }
                Sheet.Queue -> QueueSheet(npVm)
                Sheet.Subtitles -> SubtitlesSheet(npVm, onDone = appVm::dismissSheet)
                Sheet.Airplay -> Column(
                    Modifier.padding(horizontal = CastleSpace.s5).padding(bottom = CastleSpace.s7),
                    verticalArrangement = Arrangement.spacedBy(CastleSpace.s3),
                ) {
                    Text(stringResource(R.string.airplay_title), style = MaterialTheme.typography.headlineSmall)
                    Text(stringResource(R.string.airplay_body), style = MaterialTheme.typography.bodyLarge)
                    Button(onClick = appVm::dismissSheet, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.ok)) }
                }
            }
        }
    }
}

@Composable
private fun DetailPlaceholder() {
    Box(Modifier.fillMaxSize().padding(CastleSpace.s7), contentAlignment = Alignment.Center) {
        Text(stringResource(R.string.np_nothing), style = MaterialTheme.typography.headlineSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

/** Exposes the session state to the root without giving composables the session itself. */
class SessionHolder(val state: kotlinx.coroutines.flow.StateFlow<SessionState>) : androidx.lifecycle.ViewModel()
