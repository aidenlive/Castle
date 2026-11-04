package com.aidenlive.castle.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.aidenlive.castle.AppContainer
import com.aidenlive.castle.R
import com.aidenlive.castle.container
import com.aidenlive.castle.core.crp.PairingLink
import com.aidenlive.castle.data.intent.IncomingRequest
import com.aidenlive.castle.data.intent.IncomingRequests
import com.aidenlive.castle.data.session.CastSession
import com.aidenlive.castle.data.session.SessionState
import com.aidenlive.castle.ui.common.UiText
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

enum class Screen { HOME, NOW_PLAYING, SETTINGS, FIND_VIDEO }

/** One bottom sheet at a time. */
@Immutable
sealed interface Sheet {
    data object AddAddress : Sheet
    /** [nonce] gives each opening its own ViewModel, so a finished flow never replays. */
    data class Pair(val receiverId: String?, val link: PairingLink? = null, val nonce: Long = System.nanoTime()) : Sheet
    data class Picker(val receiverId: String, val enqueue: Boolean = false, val nonce: Long = System.nanoTime()) : Sheet
    data object Queue : Sheet
    data object Subtitles : Sheet
    data object Airplay : Sheet
}

/** Find video (ADR 0011 step 3) for [pageUrl], sending to [receiverId]. [nonce] gives each opening its own ViewModel. */
@Immutable
data class FindVideoRequest(val receiverId: String, val pageUrl: String, val enqueue: Boolean = false, val nonce: Long = System.nanoTime())

/** Shared items waiting for the user to choose a TV. */
@Immutable
sealed interface PendingShare {
    data class Files(val uris: List<android.net.Uri>) : PendingShare
    data class Link(val url: String) : PendingShare
}

data class NavState(
    val stack: List<Screen> = listOf(Screen.HOME),
    val sheet: Sheet? = null,
    val pending: PendingShare? = null,
    val message: UiText? = null,
    val findVideo: FindVideoRequest? = null,
) {
    val screen: Screen get() = stack.last()
}

/**
 * App-level navigation state and routing of incoming intents (share sheet, QR deep link).
 * Unidirectional: screens send intents here, this exposes one immutable [NavState].
 */
class AppViewModel(private val incoming: IncomingRequests, private val session: CastSession) : ViewModel() {
    private val _nav = MutableStateFlow(NavState())
    val nav: StateFlow<NavState> = _nav.asStateFlow()

    init {
        viewModelScope.launch {
            incoming.pending.collect { req ->
                if (req != null) {
                    route(req)
                    incoming.consume(req)
                }
            }
        }
        viewModelScope.launch {
            // Leave the now-playing screen when the session ends.
            session.state.collect { s ->
                if (s is SessionState.Idle && _nav.value.screen == Screen.NOW_PLAYING) back()
            }
        }
    }

    private fun route(req: IncomingRequest) {
        when (req) {
            is IncomingRequest.Pair -> _nav.update { it.copy(sheet = Sheet.Pair(null, req.link), stack = listOf(Screen.HOME)) }
            is IncomingRequest.ShareFiles -> _nav.update { it.copy(pending = PendingShare.Files(req.uris), stack = listOf(Screen.HOME), sheet = null) }
            is IncomingRequest.ShareLink -> _nav.update { it.copy(pending = PendingShare.Link(req.url), stack = listOf(Screen.HOME), sheet = null) }
            is IncomingRequest.Unusable -> _nav.update {
                it.copy(
                    message = UiText.res(
                        when (req.reason) {
                            IncomingRequest.Unusable.Reason.BAD_PAIR_LINK -> R.string.home_pair_link_invalid
                            IncomingRequest.Unusable.Reason.NO_LINK_IN_TEXT -> R.string.home_share_unusable_link
                            IncomingRequest.Unusable.Reason.NOTHING_SHARED -> R.string.home_share_unusable_nothing
                        },
                    ),
                )
            }
        }
    }

    fun open(screen: Screen) = _nav.update { if (it.screen == screen) it else it.copy(stack = it.stack + screen, sheet = null) }

    fun back(): Boolean {
        val s = _nav.value
        return when {
            s.sheet != null -> { _nav.update { it.copy(sheet = null) }; true }
            s.stack.size > 1 -> {
                _nav.update { it.copy(stack = it.stack.dropLast(1), findVideo = if (it.screen == Screen.FIND_VIDEO) null else it.findVideo) }
                true
            }
            else -> false
        }
    }

    /** Opens Find video in place of the picker sheet; a shared link it came from is done with. */
    fun openFindVideo(receiverId: String, pageUrl: String, enqueue: Boolean) = _nav.update {
        val req = FindVideoRequest(receiverId, pageUrl, enqueue)
        val stack = it.stack.filter { s -> s != Screen.FIND_VIDEO } + Screen.FIND_VIDEO
        it.copy(stack = stack, sheet = null, pending = null, findVideo = req)
    }

    fun show(sheet: Sheet) = _nav.update { it.copy(sheet = sheet) }
    fun dismissSheet() = _nav.update { it.copy(sheet = null) }
    fun clearPending() = _nav.update { it.copy(pending = null) }
    fun messageShown() = _nav.update { it.copy(message = null) }

    /** After media is sent: drop shared items and show now playing. */
    fun onCastStarted() = _nav.update { it.copy(sheet = null, pending = null, findVideo = null, stack = listOf(Screen.HOME, Screen.NOW_PLAYING)) }
}

/** ViewModel from the process container without a DI framework. */
@Composable
inline fun <reified VM : ViewModel> castleViewModel(key: String? = null, crossinline create: (AppContainer) -> VM): VM {
    val container = LocalContext.current.container
    return viewModel(key = key, factory = viewModelFactory { initializer { create(container) } })
}
