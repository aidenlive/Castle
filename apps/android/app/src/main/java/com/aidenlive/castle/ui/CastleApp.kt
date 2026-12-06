package com.aidenlive.castle.ui

import androidx.activity.compose.PredictiveBackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.ContentTransform
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.SharedTransitionLayout
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.adaptive.currentWindowAdaptiveInfo
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.window.core.layout.WindowWidthSizeClass
import com.aidenlive.castle.R
import com.aidenlive.castle.data.session.SessionState
import com.aidenlive.castle.ui.common.resolve
import com.aidenlive.castle.ui.components.CastleButton
import com.aidenlive.castle.ui.components.CastleSheet
import com.aidenlive.castle.ui.components.CastleSnackbarHost
import com.aidenlive.castle.ui.components.LocalScreenAnimationScope
import com.aidenlive.castle.ui.components.LocalSharedTransitionScope
import com.aidenlive.castle.ui.components.SheetTitle
import com.aidenlive.castle.ui.components.rememberHaptics
import com.aidenlive.castle.ui.findvideo.FindVideoRoute
import com.aidenlive.castle.ui.findvideo.FindVideoViewModel
import com.aidenlive.castle.ui.home.AddAddressSheet
import com.aidenlive.castle.ui.home.HomeRoute
import com.aidenlive.castle.ui.home.HomeViewModel
import com.aidenlive.castle.ui.home.RowAction
import com.aidenlive.castle.ui.nowplaying.NothingPlaying
import com.aidenlive.castle.ui.nowplaying.NowPlayingRoute
import com.aidenlive.castle.ui.nowplaying.NowPlayingViewModel
import com.aidenlive.castle.ui.nowplaying.QueueContent
import com.aidenlive.castle.ui.nowplaying.SubtitlesSheet
import com.aidenlive.castle.ui.pairing.PairingSheet
import com.aidenlive.castle.ui.pairing.PairingViewModel
import com.aidenlive.castle.ui.picker.PickerSheet
import com.aidenlive.castle.ui.picker.PickerViewModel
import com.aidenlive.castle.ui.settings.SettingsRoute
import com.aidenlive.castle.ui.settings.SettingsViewModel
import com.aidenlive.castle.ui.theme.CastleThemeExt
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map

/**
 * Root: one activity, state-driven navigation. Compact width shows one screen at a time in
 * an AnimatedContent inside a SharedTransitionLayout, so the TV card tapped on Home grows into
 * Now Playing; medium and expanded widths (tablets, unfolded foldables) show the device list
 * beside Now Playing or Settings (list-detail).
 */
@OptIn(ExperimentalSharedTransitionApi::class)
@Composable
fun CastleApp(appVm: AppViewModel) {
    val nav by appVm.nav.collectAsStateWithLifecycle()
    val homeVm = castleViewModel { HomeViewModel(it.discovery, it.network, it.localNetworkAccess, it.session, it.settings) }
    val npVm = castleViewModel { NowPlayingViewModel(it.session, it.artwork) }
    val settingsVm = castleViewModel { SettingsViewModel(it.pairingStore, it.pairing, it.settings, it.browserData, it.appearance, it.links) }
    val session = castleViewModel { SessionHolder(it.session.state) }
    val sessionState by session.state.collectAsStateWithLifecycle()
    val nowArtworkFlow = remember(npVm) { npVm.state.map { it.artwork }.distinctUntilChanged() }
    val nowArtwork: ImageBitmap? by nowArtworkFlow.collectAsStateWithLifecycle(initialValue = null)
    val haptics = rememberHaptics()
    val reduced = CastleThemeExt.reducedMotion
    val c = CastleThemeExt.colors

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

    /** Media is on its way: the confirm haptic, then Now Playing. */
    val castStarted: () -> Unit = {
        haptics.confirm()
        appVm.onCastStarted()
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
            nowArtwork = nowArtwork,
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
                FindVideoViewModel(req.receiverId, req.pageUrl, req.enqueue, it.discovery, it.mediaResolver, it.session, it.links)
            }
            FindVideoRoute(vm, onClose = { appVm.back() }, onStarted = castStarted, modifier = m)
        }
    }
    val topModifier = Modifier.graphicsLayer {
        val s = 1f - 0.08f * backProgress
        scaleX = s
        scaleY = s
    }

    Box(Modifier.fillMaxSize().background(c.background)) {
        if (wide) {
            Row(Modifier.fillMaxSize()) {
                home(Modifier.width(380.dp).fillMaxHeight())
                Box(Modifier.width(1.dp).fillMaxHeight().background(c.outlineSoft))
                Box(Modifier.weight(1f).fillMaxHeight()) {
                    when {
                        nav.screen == Screen.SETTINGS -> SettingsRoute(settingsVm) { appVm.back() }
                        nav.screen == Screen.FIND_VIDEO -> findVideo(Modifier.fillMaxSize())
                        sessionState is SessionState.Active -> nowPlaying(Modifier.fillMaxSize(), false)
                        else -> NothingPlaying(onBack = null)
                    }
                }
            }
        } else {
            SharedTransitionLayout(Modifier.fillMaxSize()) {
                AnimatedContent(
                    targetState = nav.screen,
                    transitionSpec = { screenTransition(initialState, targetState, reduced) },
                    label = "screens",
                ) { screen ->
                    CompositionLocalProvider(
                        LocalSharedTransitionScope provides this@SharedTransitionLayout,
                        LocalScreenAnimationScope provides this,
                    ) {
                        when (screen) {
                            Screen.HOME -> home(Modifier.fillMaxSize())
                            Screen.NOW_PLAYING -> nowPlaying(topModifier.fillMaxSize(), true)
                            Screen.SETTINGS -> Box(topModifier.fillMaxSize()) { SettingsRoute(settingsVm) { appVm.back() } }
                            Screen.FIND_VIDEO -> findVideo(topModifier.fillMaxSize())
                        }
                    }
                }
            }
        }
        CastleSnackbarHost(
            snackbar,
            Modifier
                .align(Alignment.BottomCenter)
                .fillMaxWidth()
                .navigationBarsPadding()
                .padding(16.dp),
        )
    }

    nav.sheet?.let { sheet ->
        CastleSheet(onDismissRequest = appVm::dismissSheet) {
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
                        PickerViewModel(sheet.receiverId, sheet.enqueue, it.discovery, it.mediaResolver, it.session, it.settings, it.links)
                    }
                    PickerSheet(
                        vm, if (sheet.enqueue) null else nav.pending,
                        onStarted = castStarted,
                        onCancel = appVm::dismissSheet,
                        onFindVideo = { url -> appVm.openFindVideo(sheet.receiverId, url, sheet.enqueue) },
                    )
                }
                Sheet.Queue -> {
                    val st by npVm.state.collectAsStateWithLifecycle()
                    QueueContent(st, npVm::jump, npVm::remove, npVm::move, npVm::setRepeat)
                }
                Sheet.Subtitles -> SubtitlesSheet(npVm, onDone = appVm::dismissSheet)
                Sheet.Airplay -> {
                    SheetTitle(stringResource(R.string.airplay_title))
                    Text(stringResource(R.string.airplay_body), color = c.textSecondary, fontSize = 16.sp)
                    CastleButton(stringResource(R.string.ok), appVm::dismissSheet, modifier = Modifier.fillMaxWidth())
                }
            }
        }
    }
}

/**
 * Screen changes: Now Playing rises in (the TV card's shared bounds carry the eye), Settings
 * and Find video slide in from the side. Reduced motion: a plain cross-fade.
 */
private fun screenTransition(from: Screen, to: Screen, reduced: Boolean): ContentTransform {
    if (reduced) return fadeIn(tween(220)) togetherWith fadeOut(tween(220))
    val forward = to.ordinal > from.ordinal
    return when {
        to == Screen.NOW_PLAYING || from == Screen.NOW_PLAYING ->
            (fadeIn(tween(320, delayMillis = 40)) + scaleIn(tween(360), initialScale = 0.97f)) togetherWith fadeOut(tween(200))
        forward ->
            (fadeIn(tween(280)) + slideInHorizontally(tween(320)) { it / 5 }) togetherWith
                (fadeOut(tween(200)) + slideOutHorizontally(tween(320)) { -it / 10 })
        else ->
            (fadeIn(tween(280)) + slideInHorizontally(tween(320)) { -it / 10 }) togetherWith
                (fadeOut(tween(200)) + slideOutHorizontally(tween(320)) { it / 5 })
    }
}

/** Exposes the session state to the root without giving composables the session itself. */
class SessionHolder(val state: kotlinx.coroutines.flow.StateFlow<SessionState>) : androidx.lifecycle.ViewModel()
