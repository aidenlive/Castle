package com.aidenlive.castle.ui.nowplaying

import androidx.compose.runtime.Immutable
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.aidenlive.castle.core.crp.Kind
import com.aidenlive.castle.core.crp.PlaybackState
import com.aidenlive.castle.core.crp.RepeatMode
import com.aidenlive.castle.core.crp.TextTrack
import com.aidenlive.castle.core.receiver.Protocol
import com.aidenlive.castle.data.adapters.LinkState
import com.aidenlive.castle.data.media.ArtworkLoader
import com.aidenlive.castle.data.session.CastSession
import com.aidenlive.castle.data.session.SessionState
import com.aidenlive.castle.ui.common.UiText
import com.aidenlive.castle.ui.common.toUiText
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

@Immutable
data class QueueRowUi(val id: String, val title: String, val kind: Kind, val current: Boolean)

@Immutable
data class NowPlayingUi(
    val active: Boolean = false,
    /** The receiver's id: ties Now Playing to its card on Home (shared-element transition). */
    val receiverId: String? = null,
    val receiverName: String = "",
    /** How the receiver is reached; gives the category badge (Roku, Cast, DLNA). */
    val protocol: Protocol? = null,
    /** The current item's id: seeds generated artwork when the item has none. */
    val itemId: String? = null,
    /** 0-based position of the current item in the queue. */
    val queueIndex: Int? = null,
    val title: String? = null,
    val subtitle: String? = null,
    val kind: Kind? = null,
    val state: PlaybackState? = null,
    val positionMs: Long = 0,
    val durationMs: Long? = null,
    val live: Boolean = false,
    val canSeek: Boolean = false,
    val canVolume: Boolean = false,
    val volume: Double? = null,
    val textTracks: List<TextTrack> = emptyList(),
    val textTrackId: String? = null,
    val queue: List<QueueRowUi> = emptyList(),
    val repeat: RepeatMode = RepeatMode.OFF,
    val hasPrevious: Boolean = false,
    val hasNext: Boolean = false,
    val showLocalNote: Boolean = false,
    val otherController: Boolean = false,
    val link: LinkState = LinkState.CONNECTED,
    val error: UiText? = null,
    val playbackError: String? = null,
    val artwork: ImageBitmap? = null,
) {
    val playing: Boolean get() = state == PlaybackState.PLAYING || state == PlaybackState.BUFFERING || state == PlaybackState.LOADING
    val buffering: Boolean get() = state == PlaybackState.BUFFERING || state == PlaybackState.LOADING

    /** Seed for generated artwork: the item, else the receiver. */
    val artSeed: String get() = itemId ?: receiverId ?: receiverName
}

class NowPlayingViewModel(private val session: CastSession, private val artworkLoader: ArtworkLoader) : ViewModel() {
    private val artwork = MutableStateFlow<Pair<String, ImageBitmap?>?>(null)

    /** Re-evaluates the extrapolated position twice a second while playing (spec: ≤ 1 s drift). */
    private val ticker = flow {
        while (true) {
            emit(System.currentTimeMillis())
            delay(500)
        }
    }

    val state: StateFlow<NowPlayingUi> = combine(session.state, ticker, artwork) { s, now, art -> build(s, now, art) }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), NowPlayingUi())

    init {
        viewModelScope.launch {
            session.state
                .map { (it as? SessionState.Active)?.status?.currentItem }
                .distinctUntilChanged { a, b -> a?.id == b?.id }
                .collect { item ->
                    if (item == null) {
                        artwork.value = null
                    } else {
                        artwork.value = item.id to null
                        val bmp = artworkLoader.load(item)
                        artwork.value = item.id to bmp?.asImageBitmap()
                    }
                }
        }
    }

    private fun build(s: SessionState, now: Long, art: Pair<String, ImageBitmap?>?): NowPlayingUi {
        val a = s as? SessionState.Active ?: return NowPlayingUi()
        val st = a.status
        val item = st?.currentItem
        val duration = st?.durationMs
        val pos = if (st == null) 0L else {
            val base = st.positionMs
            val p = if (st.state == PlaybackState.PLAYING) base + (now - a.statusAt) else base
            if (duration != null) p.coerceIn(0, duration) else p.coerceAtLeast(0)
        }
        val index = st?.index
        val queue = st?.queue.orEmpty()
        return NowPlayingUi(
            active = true,
            receiverId = a.receiverId,
            receiverName = a.receiverName,
            protocol = a.protocol,
            itemId = item?.id,
            queueIndex = index,
            title = item?.title,
            subtitle = item?.subtitle,
            kind = item?.kind,
            state = st?.state,
            positionMs = pos,
            durationMs = duration,
            live = st?.live == true || item?.live == true,
            canSeek = a.capabilities.seek && item != null && st?.live != true && duration != null,
            canVolume = a.capabilities.volume,
            volume = st?.volume,
            textTracks = item?.textTracks.orEmpty(),
            textTrackId = st?.textTrackId,
            queue = queue.mapIndexed { i, q -> QueueRowUi(q.id, q.title, q.kind, i == index) },
            repeat = st?.repeat ?: RepeatMode.OFF,
            hasPrevious = item != null,
            hasNext = index != null && (index < queue.size - 1 || st?.repeat == RepeatMode.ALL),
            showLocalNote = a.hasLocalItems,
            otherController = a.otherController,
            link = a.link,
            error = a.lastError?.toUiText(a.receiverName),
            playbackError = st?.error?.message,
            artwork = art?.takeIf { it.first == item?.id }?.second,
        )
    }

    private fun act(block: suspend CastSession.() -> Unit) {
        viewModelScope.launch { session.block() }
    }

    fun playPause() {
        // Read the screen state here: inside act {} the receiver is CastSession, whose own `state` would shadow this one.
        val playing = state.value.playing
        act { if (playing) pause() else play() }
    }
    fun back10() = act { seekBy(-10_000) }
    fun forward30() = act { seekBy(30_000) }
    fun seekTo(ms: Long) = act { seekTo(ms) }
    fun previous() = act { previous() }
    fun next() = act { next() }
    fun stop() = act { stop() }
    fun jump(id: String) = act { jump(id) }
    fun remove(id: String) = act { remove(id) }
    fun move(id: String, to: Int) = act { move(id, to) }
    fun setRepeat(mode: RepeatMode) = act { setRepeat(mode) }
    fun setTextTrack(id: String?) = act { setTextTrack(id) }
    fun setVolume(level: Float) = act { setVolume(level.toDouble()) }
    fun dismissError() = session.clearError()
}
