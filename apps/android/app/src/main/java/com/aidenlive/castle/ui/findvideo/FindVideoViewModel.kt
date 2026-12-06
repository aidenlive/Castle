package com.aidenlive.castle.ui.findvideo

import androidx.compose.runtime.Immutable
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.aidenlive.castle.R
import com.aidenlive.castle.core.crp.Format
import com.aidenlive.castle.core.crp.MediaItem
import com.aidenlive.castle.core.media.Compatibility
import com.aidenlive.castle.core.media.CompatibilityCheck
import com.aidenlive.castle.core.media.MediaDraft
import com.aidenlive.castle.core.media.SniffedStreams
import com.aidenlive.castle.core.media.StreamHeaders
import com.aidenlive.castle.core.media.StreamSniffer
import com.aidenlive.castle.core.media.UrlResolver
import com.aidenlive.castle.data.adapters.AdapterException
import com.aidenlive.castle.core.links.LinkLibrary
import com.aidenlive.castle.data.discovery.DiscoveryRepository
import com.aidenlive.castle.data.links.LinksRepository
import com.aidenlive.castle.data.media.HeaderPlan
import com.aidenlive.castle.data.media.MediaResolver
import com.aidenlive.castle.data.media.Resolved
import com.aidenlive.castle.data.session.CastSession
import com.aidenlive.castle.data.session.LoadResult
import com.aidenlive.castle.data.session.SessionError
import com.aidenlive.castle.ui.common.UiText
import com.aidenlive.castle.ui.common.streamDetail
import com.aidenlive.castle.ui.common.streamLabel
import com.aidenlive.castle.ui.common.toUiText
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import java.util.concurrent.ConcurrentHashMap

/** What the page's browser knows that the ViewModel needs: its cookies and User-Agent. */
interface BrowserInfo {
    val userAgent: String?
    fun cookiesFor(url: String): String?
}

@Immutable
data class StreamRow(val url: String, val label: UiText, val detail: String)

@Immutable
data class FindVideoUi(
    val receiverName: String,
    val pageUrl: String,
    val pageTitle: String? = null,
    val streams: List<StreamRow> = emptyList(),
    /** The page asked for a DRM key system or a manifest signalled DRM: nothing is offered. */
    val pageProtected: Boolean = false,
    /** The URL being checked and sent, while it is. */
    val sending: String? = null,
    /** The receiver is playing someone else's media: ask before replacing it (spec F5). */
    val busy: Boolean = false,
    val message: UiText? = null,
    val started: Boolean = false,
)

/**
 * Find video (ADR 0011 step 3). The screen's WebView reports what the page requests and
 * plays; this keeps the list of streams ([SniffedStreams]) and sends the chosen one. The
 * WebView callbacks arrive on its own threads, so every input here is thread-safe.
 */
class FindVideoViewModel(
    private val receiverId: String,
    startUrl: String,
    private val enqueue: Boolean,
    private val discovery: DiscoveryRepository,
    private val resolver: MediaResolver,
    private val session: CastSession,
    /** Recent links and favourites (ADR 0014): every page load is a visit; the star saves the page. Null only in tests. */
    private val links: LinksRepository? = null,
) : ViewModel() {
    private val name = discovery.find(receiverId)?.name ?: "TV"
    private val streams = SniffedStreams()
    private val manifestsAsked = ConcurrentHashMap.newKeySet<String>()
    private val typesAsked = ConcurrentHashMap.newKeySet<String>()

    @Volatile private var browser: BrowserInfo? = null
    @Volatile private var pageUrl: String = startUrl
    private var pending: MediaItem? = null

    private val _state = MutableStateFlow(FindVideoUi(name, startUrl))
    val state: StateFlow<FindVideoUi> = _state.asStateFlow()

    /** The lists, for the top bar's star. */
    val library: StateFlow<LinkLibrary> = links?.library ?: MutableStateFlow(LinkLibrary()).asStateFlow()

    /** The star: save the page as a favourite with its title, or remove it. */
    fun toggleFavorite() {
        val st = _state.value
        links?.toggleFavorite(st.pageUrl, st.pageTitle)
    }

    /** The URL the WebView should open first. */
    val startUrl: String = startUrl

    fun attach(info: BrowserInfo) {
        browser = info
    }

    /** A new top-level page started loading: its streams replace the last page's. */
    fun onPageStarted(url: String) {
        // A page load in Find video is a visit (ADR 0014); the title follows in onTitle.
        links?.visit(url)
        if (url == pageUrl && _state.value.streams.isNotEmpty()) return
        pageUrl = url
        streams.clear()
        manifestsAsked.clear()
        typesAsked.clear()
        _state.update { it.copy(pageUrl = url, pageTitle = null, streams = emptyList(), pageProtected = false, message = null) }
    }

    fun onTitle(title: String?) {
        val clean = title?.trim()?.take(200)?.takeIf { t -> t.isNotEmpty() && !t.startsWith("http") }
        _state.update { it.copy(pageTitle = clean) }
        if (clean != null) links?.retitle(pageUrl, clean)
    }

    /** Every request the page makes (WebViewClient.shouldInterceptRequest). Observes only. */
    fun onRequest(url: String, method: String?, headers: Map<String, String>) {
        if (method.equals("POST", ignoreCase = true) && LICENSE.containsMatchIn(url)) {
            streams.markDrm()
            publish()
            return
        }
        handle(StreamSniffer.classify(url, null, headers), headers)
    }

    /** A `<video>`/`<audio>` source the page script reported (JavaScript bridge). */
    fun onMediaElement(src: String, audio: Boolean) {
        if (src.length > 4096) return
        if (src.startsWith("blob:")) { onMse(); return }
        when (val r = StreamSniffer.classify(src, null, emptyMap(), fromMediaElement = true, audioElement = audio)) {
            is StreamSniffer.Result.NeedsType -> if (typesAsked.add(r.url)) {
                viewModelScope.launch {
                    val type = resolver.contentTypeOf(r.url, headersFor(r.url, null, emptyMap()))
                    handle(StreamSniffer.classify(r.url, type, emptyMap(), fromMediaElement = true, audioElement = audio), emptyMap())
                }
            }
            else -> handle(r, emptyMap())
        }
    }

    /** The page plays from a MediaSource: its streams arrive as requests, not element sources. */
    fun onMse() {
        streams.markMse()
    }

    /** The page asked for a DRM key system (EME): ADR 0011 refuses the page's video. */
    fun onEme() {
        streams.markDrm()
        publish()
    }

    private fun handle(r: StreamSniffer.Result, requestHeaders: Map<String, String>) {
        val s = r as? StreamSniffer.Result.Stream ?: return
        val draft = s.draft.copy(headers = headersFor(s.draft.url, s.draft.format, requestHeaders))
        if (!streams.add(draft, s.partial)) return
        publish()
        if ((draft.format == Format.HLS || draft.format == Format.DASH) && manifestsAsked.add(draft.url)) {
            viewModelScope.launch {
                val text = resolver.manifestText(draft.url, draft.headers) ?: return@launch
                if (streams.onManifest(draft.url, text)) publish()
            }
        }
    }

    private fun headersFor(url: String, format: Format?, request: Map<String, String>): Map<String, String> {
        val b = browser
        return StreamHeaders.capture(url, format, request, pageUrl, b?.userAgent, runCatching { b?.cookiesFor(url) }.getOrNull())
    }

    private fun publish() {
        val shown = streams.shown()
        val protectedPage = streams.pageUsesDrm
        _state.update { st ->
            st.copy(
                streams = if (protectedPage) emptyList() else shown.map { StreamRow(it.url, streamLabel(it), streamDetail(it.url)) },
                pageProtected = protectedPage,
            )
        }
    }

    /** "Cast this": check DRM and headers against the receiver, then send (ADR 0011). */
    fun cast(url: String) {
        if (_state.value.sending != null) return
        val draft: MediaDraft = streams.find(url) ?: return
        viewModelScope.launch {
            _state.update { it.copy(sending = url, message = null, busy = false) }
            val receiver = discovery.find(receiverId) ?: return@launch fail(UiText.res(R.string.error_unreachable, name))
            val caps = session.prepare(receiver).getOrElse { e ->
                val err = (e as? AdapterException)?.let { SessionError(it.reason, it.detail) } ?: SessionError(AdapterException.Reason.UNREACHABLE, null)
                return@launch fail(err.toUiText(name))
            }
            val title = _state.value.pageTitle ?: draft.title
            val item = when (val r = resolver.prepare(draft.copy(title = title))) {
                is Resolved.Ok -> r.item
                is Resolved.Refused -> return@launch fail(UiText.Raw(r.message ?: UrlResolver.PROTECTED_MESSAGE))
                else -> return@launch fail(UiText.Raw(UrlResolver.PROTECTED_MESSAGE))
            }
            val protocol = DiscoveryRepository.endpointFor(receiver)?.protocol
            when (val plan = HeaderPlan.decide(protocol, caps, item) { resolver.needsHeaders(it) }) {
                HeaderPlan.CastCannot -> fail(UiText.res(R.string.find_headers_cast, name))
                HeaderPlan.TvCannot -> fail(UiText.res(R.string.find_headers_tv, name))
                is HeaderPlan.Send -> when (val c = CompatibilityCheck.check(plan.item, plan.caps)) {
                    is Compatibility.Incompatible -> fail(UiText.Raw(c.primary.message))
                    else -> load(plan.item, replace = false)
                }
            }
        }
    }

    /** After [FindVideoUi.busy]: replace what the TV is playing. */
    fun replace() {
        val item = pending ?: return
        viewModelScope.launch { load(item, replace = true) }
    }

    fun keep() {
        pending = null
        _state.update { it.copy(busy = false, sending = null) }
    }

    fun messageShown() = _state.update { it.copy(message = null) }

    private suspend fun load(item: MediaItem, replace: Boolean) {
        val receiver = discovery.find(receiverId) ?: return fail(UiText.res(R.string.error_unreachable, name))
        if (enqueue) {
            val err = session.enqueue(listOf(item), next = false)
            _state.update { if (err == null) it.copy(started = true, sending = null) else it.copy(sending = null, message = err.toUiText(name)) }
            return
        }
        when (val r = session.load(receiver, listOf(item), replace = replace)) {
            LoadResult.Started -> _state.update { it.copy(started = true, sending = null, busy = false) }
            is LoadResult.Busy -> {
                pending = item
                _state.update { it.copy(busy = true) }
            }
            is LoadResult.Failed -> fail(r.error.toUiText(name))
        }
    }

    private fun fail(text: UiText) {
        pending = null
        _state.update { it.copy(sending = null, busy = false, message = text) }
    }

    private companion object {
        /** DRM licence requests (Widevine, PlayReady, FairPlay): a sign the page's video is protected. */
        val LICENSE = Regex("(?i)(widevine|playready|fairplay|/licen[cs]e|drm[/._-]?licen|/getlicense|/rightsmanager)")
    }
}
