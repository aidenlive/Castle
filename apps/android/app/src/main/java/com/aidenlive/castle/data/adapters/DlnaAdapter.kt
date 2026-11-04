package com.aidenlive.castle.data.adapters

import com.aidenlive.castle.core.crp.Capabilities
import com.aidenlive.castle.core.crp.Command
import com.aidenlive.castle.core.crp.ErrorCode
import com.aidenlive.castle.core.crp.Kind
import com.aidenlive.castle.core.crp.MediaItem
import com.aidenlive.castle.core.crp.PlaybackError
import com.aidenlive.castle.core.crp.PlaybackErrorCode
import com.aidenlive.castle.core.crp.PlaybackState
import com.aidenlive.castle.core.crp.Status
import com.aidenlive.castle.core.dlna.DlnaClient
import com.aidenlive.castle.core.dlna.DlnaDevice
import com.aidenlive.castle.core.dlna.UpnpFault
import com.aidenlive.castle.core.net.HttpRequest
import com.aidenlive.castle.core.net.UrlConnectionTransport
import com.aidenlive.castle.core.receiver.Endpoint
import com.aidenlive.castle.core.receiver.Protocol
import com.aidenlive.castle.core.session.AppQueue
import com.aidenlive.castle.core.session.QueueException
import com.aidenlive.castle.core.xml.XmlException
import com.aidenlive.castle.data.settings.SettingsRepository
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.IOException

/**
 * UPnP AV / DLNA renderers. No native queue: the connection keeps an [AppQueue] and loads
 * the next item when the renderer stops at the end of one. Status is polled once a second.
 *
 * Renderers can't send request headers. A progressive web file that needs them (ADR 0011,
 * Find video) goes through [relay]: the phone fetches it with the headers and serves it on
 * the LAN. Streams (HLS/DASH) that need headers are refused before they get here.
 */
class DlnaAdapter(
    @Suppress("unused") private val settings: SettingsRepository,
    private val relay: (MediaItem) -> MediaItem = { it },
) : ReceiverAdapter {
    override val protocol = Protocol.DLNA

    override suspend fun connect(endpoint: Endpoint, receiverName: String): Connection = withContext(Dispatchers.IO) {
        val location = endpoint.details[Endpoint.DETAIL_LOCATION]
            ?: throw AdapterException(AdapterException.Reason.RECEIVER_ERROR, "No description URL")
        try {
            val res = UrlConnectionTransport.execute(HttpRequest("GET", location, readTimeoutMs = 4_000, maxResponseBytes = 256 * 1024))
            if (res.status != 200) throw AdapterException(AdapterException.Reason.UNREACHABLE, "Description answered ${res.status}")
            val client = DlnaClient(DlnaDevice.parse(res.text, location))
            // The connection provides the queue itself, so it advertises one.
            val caps = client.capabilities().copy(queue = true, seek = !client.quirks.seekUnsupported)
            DlnaConnection(client, caps, relay).also { it.start() }
        } catch (e: IOException) {
            throw AdapterException(AdapterException.Reason.UNREACHABLE, e.message, e)
        } catch (e: XmlException) {
            throw AdapterException(AdapterException.Reason.RECEIVER_ERROR, e.message, e)
        }
    }
}

private class DlnaConnection(
    private val client: DlnaClient,
    override val capabilities: Capabilities,
    private val relay: (MediaItem) -> MediaItem,
) : Connection {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val mutex = Mutex()
    private val queue = AppQueue()
    private val _status = MutableStateFlow<Status?>(null)
    override val status: StateFlow<Status?> = _status.asStateFlow()
    private val _link = MutableStateFlow(LinkState.CONNECTED)
    override val link: StateFlow<LinkState> = _link.asStateFlow()
    override val controllerId: String? = null

    private var seq = 0L
    private var state = PlaybackState.IDLE
    private var positionMs = 0L
    private var durationMs: Long? = null
    private var error: PlaybackError? = null
    private var volume: Double? = null

    /** True once the renderer reported PLAYING for the current item: only then is a STOPPED a natural end. */
    private var sawPlaying = false
    private var itemStartedAt = 0L

    fun start() {
        scope.launch {
            var failures = 0
            while (isActive) {
                try {
                    mutex.withLock { poll() }
                    failures = 0
                    _link.value = LinkState.CONNECTED
                } catch (e: IOException) {
                    failures++
                    _link.value = if (failures > 10) LinkState.LOST else LinkState.RECONNECTING
                } catch (e: XmlException) {
                    failures++
                } catch (e: UpnpFault) {
                    failures++
                }
                delay(POLL_MS)
            }
        }
    }

    private fun poll() {
        val ti = client.transportInfo()
        val current = queue.current
        val reported = ti.playbackState
        if (current != null && current.kind != Kind.IMAGE) {
            val pi = client.positionInfo()
            pi.relTimeMs?.let { positionMs = it }
            durationMs = pi.durationMs ?: current.durationMs
        }
        val previous = state
        when {
            current == null -> state = PlaybackState.IDLE
            ti.isError -> {
                state = PlaybackState.ERROR
                error = PlaybackError(PlaybackErrorCode.UNKNOWN, "The TV couldn't play this item.", current.id)
            }
            current.kind == Kind.IMAGE -> {
                // Renderers keep showing a photo; advance on Castle's own slideshow timer.
                if (state != PlaybackState.PAUSED) state = PlaybackState.PLAYING
                val shown = System.currentTimeMillis() - itemStartedAt
                positionMs = shown.coerceAtMost((current.imageDurationMs ?: 6_000).toLong())
                durationMs = (current.imageDurationMs ?: 6_000).toLong()
                if (state == PlaybackState.PLAYING && shown >= (current.imageDurationMs ?: 6_000)) apply(queue.onItemEnded())
            }
            reported == PlaybackState.PLAYING -> { sawPlaying = true; state = PlaybackState.PLAYING }
            reported == PlaybackState.PAUSED -> state = PlaybackState.PAUSED
            reported == PlaybackState.BUFFERING -> state = if (sawPlaying) PlaybackState.BUFFERING else PlaybackState.LOADING
            reported == PlaybackState.IDLE && sawPlaying && state != PlaybackState.ENDED -> apply(queue.onItemEnded())
            else -> Unit
        }
        publish(bump = state != previous)
    }

    /** Acts on a queue step. Caller holds [mutex]. */
    private fun apply(step: AppQueue.Step) {
        when (step) {
            is AppQueue.Step.Start -> startItem(step.item)
            AppQueue.Step.Ended -> {
                state = PlaybackState.ENDED
                sawPlaying = false
            }
            AppQueue.Step.Stop -> {
                runCatching { client.stop() }
                state = PlaybackState.IDLE
                sawPlaying = false
            }
            AppQueue.Step.None -> Unit
        }
    }

    private fun startItem(item: MediaItem) {
        sawPlaying = false
        error = null
        positionMs = 0
        durationMs = item.durationMs
        state = PlaybackState.LOADING
        itemStartedAt = System.currentTimeMillis()
        runCatching { client.stop() } // many renderers refuse SetAVTransportURI while playing
        // The queue keeps the original item; the renderer gets the relayed URL when headers are needed.
        client.load(if (item.headers.isEmpty()) item else relay(item))
        client.play()
    }

    private fun publish(bump: Boolean) {
        if (bump || _status.value == null) seq++
        val current = queue.current
        _status.value = Status(
            seq = seq,
            state = state,
            positionMs = positionMs.coerceAtLeast(0),
            durationMs = durationMs,
            live = current?.live,
            index = queue.index,
            itemId = current?.id,
            queue = queue.items,
            repeat = queue.repeat,
            volume = volume,
            error = if (state == PlaybackState.ERROR) error ?: PlaybackError(PlaybackErrorCode.UNKNOWN, "The TV couldn't play this item.", current?.id) else null,
            updatedAt = System.currentTimeMillis(),
        )
    }

    override suspend fun send(command: Command): Status = withContext(Dispatchers.IO) {
        mutex.withLock {
            try {
                handle(command)
            } catch (e: QueueException) {
                throw AdapterException(
                    when (e.code) {
                        ErrorCode.NOT_FOUND -> AdapterException.Reason.NOT_FOUND
                        ErrorCode.CONFLICT -> AdapterException.Reason.CONFLICT
                        else -> AdapterException.Reason.RECEIVER_ERROR
                    },
                    e.message, e,
                )
            } catch (e: UpnpFault) {
                throw AdapterException(AdapterException.Reason.RECEIVER_ERROR, e.description ?: e.message, e)
            } catch (e: IOException) {
                throw AdapterException(AdapterException.Reason.UNREACHABLE, e.message, e)
            } catch (e: XmlException) {
                throw AdapterException(AdapterException.Reason.RECEIVER_ERROR, e.message, e)
            }
            seq++
            publish(bump = false)
            _status.value!!
        }
    }

    private fun handle(c: Command) {
        val nothingLoaded = queue.current == null
        fun requireLoaded() {
            if (nothingLoaded) throw AdapterException(AdapterException.Reason.CONFLICT, "Nothing is loaded.")
        }
        when (c) {
            is Command.Load -> {
                apply(queue.load(c.items, c.startIndex ?: 0))
                c.startPositionMs?.takeIf { it > 0 && capabilities.seek }?.let { runCatching { client.seek(it) } }
                if (c.autoplay == false) runCatching { client.pause() }
            }
            is Command.Play -> when (state) {
                PlaybackState.ENDED -> apply(queue.load(queue.items, 0))
                else -> { requireLoaded(); client.play(); if (queue.current?.kind == Kind.IMAGE) state = PlaybackState.PLAYING }
            }
            is Command.Pause -> { requireLoaded(); client.pause(); state = PlaybackState.PAUSED }
            is Command.Stop -> { apply(AppQueue.Step.Stop); queue.clear(); positionMs = 0; durationMs = null }
            is Command.Seek -> {
                requireLoaded()
                if (!capabilities.seek) throw AdapterException(AdapterException.Reason.UNSUPPORTED_COMMAND, "This TV doesn't support seeking.")
                val target = (c.positionMs ?: (positionMs + (c.deltaMs ?: 0))).coerceAtLeast(0).let { t -> durationMs?.let { minOf(t, it) } ?: t }
                client.seek(target)
                positionMs = target
            }
            is Command.Next -> apply(queue.next())
            is Command.Previous -> apply(queue.previous(positionMs))
            is Command.Jump -> apply(queue.jump(c.itemId))
            is Command.QueueAdd -> apply(queue.add(c.items, c.position ?: com.aidenlive.castle.core.crp.QueuePosition.END, idleOrEnded = state == PlaybackState.IDLE || state == PlaybackState.ENDED))
            is Command.QueueRemove -> apply(queue.remove(c.itemIds))
            is Command.QueueMove -> queue.move(c.itemId, c.toIndex)
            is Command.SetRepeat -> queue.repeat = c.mode
            is Command.SetTextTrack -> if (c.trackId != null) throw AdapterException(AdapterException.Reason.UNSUPPORTED_COMMAND, "Subtitles aren't available on DLNA TVs.")
            is Command.SetAudioTrack -> throw AdapterException(AdapterException.Reason.UNSUPPORTED_COMMAND)
            is Command.SetVolume -> { client.setVolume(c.level); volume = c.level }
        }
    }

    override suspend fun close() {
        scope.cancel()
    }

    private companion object {
        const val POLL_MS = 1_000L
    }
}
