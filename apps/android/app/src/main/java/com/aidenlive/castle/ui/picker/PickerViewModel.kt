package com.aidenlive.castle.ui.picker

import android.net.Uri
import androidx.compose.runtime.Immutable
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.aidenlive.castle.R
import com.aidenlive.castle.core.crp.MediaItem
import com.aidenlive.castle.core.media.Compatibility
import com.aidenlive.castle.core.media.CompatibilityCheck
import com.aidenlive.castle.core.media.MediaDraft
import com.aidenlive.castle.core.media.MediaRanking
import com.aidenlive.castle.core.media.UrlResolver
import com.aidenlive.castle.data.adapters.AdapterException
import com.aidenlive.castle.core.links.LinkLibrary
import com.aidenlive.castle.data.discovery.DiscoveryRepository
import com.aidenlive.castle.data.links.LinksRepository
import com.aidenlive.castle.data.media.MediaResolver
import com.aidenlive.castle.data.media.RefusalReason
import com.aidenlive.castle.data.media.Resolved
import com.aidenlive.castle.data.session.CastSession
import com.aidenlive.castle.data.session.LoadResult
import com.aidenlive.castle.data.session.SessionError
import com.aidenlive.castle.data.settings.SettingsRepository
import com.aidenlive.castle.ui.PendingShare
import com.aidenlive.castle.ui.common.UiText
import com.aidenlive.castle.ui.common.streamDetail
import com.aidenlive.castle.ui.common.streamLabel
import com.aidenlive.castle.ui.common.toUiText
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

@Immutable
data class LeftOut(val title: String, val reason: UiText)

/** One find on a page, offered when there are several (ADR 0011 step 2). */
@Immutable
data class StreamChoice(val label: UiText, val detail: String, val playsHere: Boolean)

@Immutable
sealed interface PickerUi {
    val name: String

    data class Choose(override val name: String, val linkError: UiText? = null) : PickerUi
    data class Preparing(override val name: String, val connecting: Boolean) : PickerUi

    /** Some items can't play: they are listed with reasons, never silently dropped (spec F3). */
    data class Review(override val name: String, val playable: List<MediaItem>, val leftOut: List<LeftOut>, val subtitleWarning: Boolean) : PickerUi
    data class Busy(override val name: String, val playable: List<MediaItem>) : PickerUi
    data class Failed(override val name: String, val text: UiText, val leftOut: List<LeftOut> = emptyList()) : PickerUi
    data class Started(override val name: String) : PickerUi

    /**
     * Several videos on the page: best first, the ones this TV can't play last and marked.
     * [pageUrl] is the page they came from, offered for Save (ADR 0014).
     */
    data class Choices(override val name: String, val choices: List<StreamChoice>, val pageUrl: String? = null) : PickerUi

    /** Nothing found without running the page: offer Find video. [autoOpen] for shared links. */
    data class NeedsBrowser(override val name: String, val pageUrl: String, val autoOpen: Boolean) : PickerUi

    /** A site that plays only in its own app (ADR 0011): name it and offer to open it there. */
    data class ProtectedSite(override val name: String, val siteName: String, val url: String, val message: String) : PickerUi
}

/** Media module front end: resolve, check against the receiver, then load (spec F3). */
class PickerViewModel(
    private val receiverId: String,
    /** Add to the current queue instead of replacing it (the "Add" button on Now Playing). */
    private val enqueue: Boolean,
    private val discovery: DiscoveryRepository,
    private val resolver: MediaResolver,
    private val session: CastSession,
    private val settings: SettingsRepository,
    /** Recent links and favourites (ADR 0014); null only in tests. */
    private val links: LinksRepository? = null,
) : ViewModel() {
    private val name = discovery.find(receiverId)?.name ?: "TV"
    private val _state = MutableStateFlow<PickerUi>(PickerUi.Choose(name))
    val state: StateFlow<PickerUi> = _state.asStateFlow()

    /** The Link section's Favourites and Recent. */
    val library: StateFlow<LinkLibrary> = links?.library ?: MutableStateFlow(LinkLibrary()).asStateFlow()

    fun onPicked(uris: List<Uri>) {
        if (uris.isEmpty()) return
        process { resolver.fromUris(uris, settings.settings.first().photoSeconds) }
    }

    private var choices: List<MediaDraft> = emptyList()

    /** True while the link being resolved came from the share sheet: Find video then opens by itself. */
    private var linkFromShare = false

    fun onLink(text: String) = onLink(text, fromShare = false)

    private fun onLink(text: String, fromShare: Boolean) {
        if (text.isBlank()) return
        linkFromShare = fromShare
        // Every web link that enters the link flow is a visit (ADR 0014), whatever comes of it.
        val url = UrlResolver.extractUrl(text)
        if (url != null) links?.visit(url)
        process {
            listOf(resolver.fromLink(text) { title -> if (url != null) links?.retitle(url, title) })
        }
    }

    /** A tap on a favourite or a recent link: the normal link flow. */
    fun openSaved(url: String) = onLink(url, fromShare = false)

    /** Save or unsave a link (row menu, the chooser's and the protected-site message's Save). */
    fun toggleFavorite(url: String) {
        links?.toggleFavorite(url)
    }

    fun renameFavorite(url: String, name: String) {
        links?.rename(url, name)
    }

    fun removeRecent(url: String) {
        links?.removeRecent(url)
    }

    fun moveFavorite(url: String, to: Int) {
        links?.move(url, to)
    }

    fun sendShared(pending: PendingShare) = when (pending) {
        is PendingShare.Files -> onPicked(pending.uris)
        is PendingShare.Link -> onLink(pending.url, fromShare = true)
    }

    /** The person picked [index] of [PickerUi.Choices]: check it just before sending (signed URLs). */
    fun onChoose(index: Int) {
        val draft = choices.getOrNull(index) ?: return
        process { listOf(resolver.prepare(draft)) }
    }

    /** The web address in [text] for Find video, or null when there is none. */
    fun findVideoUrl(text: String): String? = UrlResolver.extractUrl(text) ?: UrlResolver.extractUrl("https://" + text.trim())

    fun playRest() {
        val s = _state.value as? PickerUi.Review ?: return
        load(s.playable, replace = false)
    }

    fun replace() {
        val s = _state.value as? PickerUi.Busy ?: return
        load(s.playable, replace = true)
    }

    fun back() {
        _state.value = PickerUi.Choose(name)
    }

    private fun process(resolve: suspend () -> List<Resolved>) {
        viewModelScope.launch {
            _state.value = PickerUi.Preparing(name, connecting = true)
            val receiver = discovery.find(receiverId) ?: run {
                _state.value = PickerUi.Failed(name, UiText.res(R.string.error_unreachable, name))
                return@launch
            }
            val caps = session.prepare(receiver).getOrElse { e ->
                val err = (e as? AdapterException)?.let { SessionError(it.reason, it.detail) } ?: SessionError(AdapterException.Reason.UNREACHABLE, null)
                _state.value = PickerUi.Failed(name, err.toUiText(name))
                return@launch
            }
            _state.value = PickerUi.Preparing(name, connecting = false)
            val resolved = resolve()
            // A link's page can answer with a choice, Find video, or a named site instead of media.
            when (val single = resolved.singleOrNull()) {
                is Resolved.Choices -> {
                    choices = MediaRanking.preferSupported(single.finds, caps)
                    _state.value = PickerUi.Choices(
                        name, choices.map { StreamChoice(streamLabel(it), streamDetail(it.url), MediaRanking.supports(it, caps)) }, single.pageUrl,
                    )
                    return@launch
                }
                is Resolved.NeedsBrowser -> {
                    _state.value = PickerUi.NeedsBrowser(name, single.pageUrl, autoOpen = linkFromShare)
                    return@launch
                }
                is Resolved.ProtectedSite -> {
                    _state.value = PickerUi.ProtectedSite(name, single.siteName, single.url, single.message)
                    return@launch
                }
                else -> Unit
            }
            val playable = ArrayList<MediaItem>()
            val leftOut = ArrayList<LeftOut>()
            var subtitleWarning = false
            for (r in resolved) {
                when (r) {
                    is Resolved.Refused -> leftOut += LeftOut(r.title, refusal(r))
                    // Only links resolve to these, and a link is resolved on its own (handled above).
                    is Resolved.Choices, is Resolved.NeedsBrowser, is Resolved.ProtectedSite -> Unit
                    is Resolved.Ok -> when (val c = CompatibilityCheck.check(r.item, caps, r.probe)) {
                        Compatibility.Compatible -> playable += r.item
                        is Compatibility.Warn -> { playable += r.item; subtitleWarning = true }
                        is Compatibility.Incompatible -> leftOut += LeftOut(r.item.title, UiText.Raw(c.primary.message))
                    }
                }
            }
            when {
                // A single bad link goes back to the link field with the reason under it.
                playable.isEmpty() && resolved.size == 1 && resolved.single().isLink() ->
                    _state.value = PickerUi.Choose(name, linkError = leftOut.single().reason)
                playable.isEmpty() -> _state.value = PickerUi.Failed(name, UiText.res(R.string.send_none_playable, name), leftOut)
                leftOut.isNotEmpty() || subtitleWarning -> _state.value = PickerUi.Review(name, playable, leftOut, subtitleWarning)
                else -> load(playable, replace = false)
            }
        }
    }

    private fun Resolved.isLink() = this is Resolved.Refused && reason in setOf(
        RefusalReason.NOT_A_LINK, RefusalReason.NO_MEDIA_ON_PAGE, RefusalReason.UNREACHABLE_LINK, RefusalReason.PROTECTED,
    )

    private fun refusal(r: Resolved.Refused): UiText = when (r.reason) {
        RefusalReason.UNSUPPORTED_FILE -> UiText.res(R.string.refuse_unsupported_file)
        RefusalReason.UNREADABLE -> UiText.res(R.string.refuse_unreadable)
        RefusalReason.NO_WIFI -> UiText.res(R.string.refuse_no_wifi)
        RefusalReason.NOT_A_LINK -> UiText.res(R.string.refuse_not_a_link)
        RefusalReason.UNREACHABLE_LINK -> UiText.res(R.string.refuse_unreachable_link)
        // These come from core with the spec's exact wording.
        RefusalReason.NO_MEDIA_ON_PAGE, RefusalReason.PROTECTED -> r.message?.let { UiText.Raw(it) } ?: UiText.res(R.string.refuse_unsupported_file)
    }

    private fun load(items: List<MediaItem>, replace: Boolean) {
        viewModelScope.launch {
            val receiver = discovery.find(receiverId) ?: run {
                _state.value = PickerUi.Failed(name, UiText.res(R.string.error_unreachable, name))
                return@launch
            }
            _state.value = PickerUi.Preparing(name, connecting = false)
            if (enqueue) {
                val err = session.enqueue(items, next = false)
                _state.value = if (err == null) PickerUi.Started(name) else PickerUi.Failed(name, err.toUiText(name))
                return@launch
            }
            _state.value = when (val r = session.load(receiver, items, replace = replace)) {
                LoadResult.Started -> PickerUi.Started(name)
                is LoadResult.Busy -> PickerUi.Busy(name, items)
                is LoadResult.Failed -> PickerUi.Failed(name, r.error.toUiText(name))
            }
        }
    }
}
