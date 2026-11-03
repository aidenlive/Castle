package com.aidenlive.castle.data.session

import android.content.Context
import com.aidenlive.castle.core.crp.Capabilities
import com.aidenlive.castle.core.crp.Command
import com.aidenlive.castle.core.crp.MediaItem
import com.aidenlive.castle.core.crp.Origin
import com.aidenlive.castle.core.crp.PlaybackState
import com.aidenlive.castle.core.crp.QueuePosition
import com.aidenlive.castle.core.crp.RepeatMode
import com.aidenlive.castle.core.crp.Status
import com.aidenlive.castle.core.receiver.Endpoint
import com.aidenlive.castle.core.receiver.Protocol
import com.aidenlive.castle.core.receiver.Receiver
import com.aidenlive.castle.data.adapters.AdapterException
import com.aidenlive.castle.data.adapters.Connection
import com.aidenlive.castle.data.adapters.LinkState
import com.aidenlive.castle.data.adapters.ReceiverAdapter
import com.aidenlive.castle.data.discovery.DiscoveryRepository
import com.aidenlive.castle.data.serve.CastleSessionService
import com.aidenlive.castle.data.serve.LocalMediaHost
import com.aidenlive.castle.data.settings.SettingsRepository
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull
import java.security.SecureRandom

data class SessionError(val reason: AdapterException.Reason, val detail: String?)

sealed interface SessionState {
    data object Idle : SessionState

    data class Connecting(val receiverId: String, val receiverName: String) : SessionState

    data class Active(
        val receiverId: String,
        val receiverName: String,
        val protocol: Protocol,
        val capabilities: Capabilities,
        val status: Status?,
        /** Local time the [status] arrived, to extrapolate the position between updates. */
        val statusAt: Long,
        val link: LinkState,
        /** Something on the queue is served by this phone (spec F6 warning). */
        val hasLocalItems: Boolean,
        /** The receiver's current playback was started by another device (spec F5). */
        val otherController: Boolean,
        val lastError: SessionError? = null,
    ) : SessionState

    data class Failed(val receiverName: String, val error: SessionError) : SessionState
}

sealed interface LoadResult {
    data object Started : LoadResult

    /** The receiver is playing someone else's media; ask before replacing it. */
    data class Busy(val status: Status) : LoadResult

    data class Failed(val error: SessionError) : LoadResult
}

/**
 * Session module (architecture.md): one active cast session — connection, queue commands,
 * status, reconnection. Lives for the process; the foreground service keeps the process
 * alive while a session is active.
 */
class CastSession(
    private val context: Context,
    private val scope: CoroutineScope,
    private val adapters: Map<Protocol, ReceiverAdapter>,
    private val mediaHost: LocalMediaHost,
    @Suppress("unused") private val settings: SettingsRepository,
) {
    private val _state = MutableStateFlow<SessionState>(SessionState.Idle)
    val state: StateFlow<SessionState> = _state.asStateFlow()

    private val mutex = Mutex()
    private var connection: Connection? = null
    private var connectedTo: String? = null
    private var followJob: Job? = null
    private val random = SecureRandom()

    private fun newCommandId(): String {
        val a = "0123456789abcdefghijklmnopqrstuvwxyz"
        return "c-" + (1..12).map { a[random.nextInt(a.length)] }.joinToString("")
    }

    /** Connects (or keeps the existing connection) to [receiver]'s best endpoint. */
    private suspend fun ensureConnected(receiver: Receiver, endpoint: Endpoint): Connection {
        connection?.let { if (connectedTo == receiver.id) return it }
        // Switching receivers: keep serving, the new queue's local items are already registered.
        leaveLocked(stopServing = false)
        _state.value = SessionState.Connecting(receiver.id, receiver.name)
        val adapter = adapters[endpoint.protocol] ?: throw AdapterException(AdapterException.Reason.UNSUPPORTED_COMMAND, "No adapter for ${endpoint.protocol}")
        val conn = try {
            adapter.connect(endpoint, receiver.name)
        } catch (e: AdapterException) {
            _state.value = SessionState.Failed(receiver.name, SessionError(e.reason, e.detail))
            throw e
        }
        connection = conn
        connectedTo = receiver.id
        follow(receiver, endpoint.protocol, conn)
        return conn
    }

    private fun follow(receiver: Receiver, protocol: Protocol, conn: Connection) {
        followJob?.cancel()
        followJob = scope.launch {
            // Only a queue that existed and then emptied ends local serving; the receiver's
            // first status (before our load lands) is often idle and empty.
            var hadQueue = false
            combine(conn.status, conn.link) { s, l -> s to l }.collect { (s, l) ->
                if (s?.queue?.isNotEmpty() == true) hadQueue = true
                _state.update { prev ->
                    val lastError = (prev as? SessionState.Active)?.lastError
                    SessionState.Active(
                        receiverId = receiver.id,
                        receiverName = receiver.name,
                        protocol = protocol,
                        capabilities = conn.capabilities,
                        status = s,
                        statusAt = System.currentTimeMillis(),
                        link = l,
                        hasLocalItems = s?.queue?.any { it.origin == Origin.LOCAL } == true,
                        otherController = s != null && isForeign(s, conn),
                        lastError = lastError,
                    )
                }
                if (hadQueue && s != null && s.state == PlaybackState.IDLE && s.queue.isEmpty() && mediaHost.active) {
                    // The receiver's queue is gone: nothing will fetch our files any more.
                    hadQueue = false
                    mediaHost.stop()
                }
            }
        }
    }

    private fun isForeign(s: Status, conn: Connection): Boolean {
        val playing = s.state in setOf(PlaybackState.PLAYING, PlaybackState.PAUSED, PlaybackState.BUFFERING, PlaybackState.LOADING)
        if (!playing) return false
        val c = s.controller
        return if (c != null) c != conn.controllerId else s.queue.isEmpty()
    }

    /** Connects ahead of sending, so items can be checked against the receiver's real capabilities. */
    suspend fun prepare(receiver: Receiver): Result<Capabilities> = mutex.withLock {
        val endpoint = DiscoveryRepository.endpointFor(receiver)
            ?: return@withLock Result.failure(AdapterException(AdapterException.Reason.UNSUPPORTED_COMMAND))
        try {
            Result.success(ensureConnected(receiver, endpoint).capabilities)
        } catch (e: AdapterException) {
            Result.failure(e)
        }
    }

    /**
     * Replaces the receiver's queue with [items]. When the receiver is playing someone else's
     * media and [replace] is false, returns [LoadResult.Busy] without touching it (spec F5).
     */
    suspend fun load(receiver: Receiver, items: List<MediaItem>, startIndex: Int = 0, replace: Boolean = false): LoadResult = mutex.withLock {
        val endpoint = DiscoveryRepository.endpointFor(receiver)
            ?: return@withLock LoadResult.Failed(SessionError(AdapterException.Reason.UNSUPPORTED_COMMAND, null))
        try {
            val conn = ensureConnected(receiver, endpoint)
            val first = withTimeoutOrNull(3_000) { conn.status.filterNotNull().first() }
            if (!replace && first != null && isForeign(first, conn)) return@withLock LoadResult.Busy(first)
            // Tokens from an earlier queue end with it (ADR 0010); this queue's stay.
            mediaHost.retainOnly(items.filter { it.origin == Origin.LOCAL }.map { it.url }.toSet())
            if (items.any { it.origin == Origin.LOCAL }) CastleSessionService.start(context)
            conn.send(Command.Load(newCommandId(), items, startIndex = startIndex.takeIf { it > 0 }))
            CastleSessionService.start(context)
            LoadResult.Started
        } catch (e: AdapterException) {
            LoadResult.Failed(SessionError(e.reason, e.detail))
        }
    }

    /** Adds to the queue without interrupting. */
    suspend fun enqueue(items: List<MediaItem>, next: Boolean) = command { Command.QueueAdd(it, items, if (next) QueuePosition.NEXT else QueuePosition.END) }

    suspend fun play() = command { Command.Play(it) }
    suspend fun pause() = command { Command.Pause(it) }
    suspend fun seekTo(ms: Long) = command { Command.Seek(it, positionMs = ms.coerceAtLeast(0)) }
    suspend fun seekBy(deltaMs: Long) = command { Command.Seek(it, deltaMs = deltaMs) }
    suspend fun next() = command { Command.Next(it) }
    suspend fun previous() = command { Command.Previous(it) }
    suspend fun jump(itemId: String) = command { Command.Jump(it, itemId) }
    suspend fun remove(itemId: String) = command { Command.QueueRemove(it, listOf(itemId)) }
    suspend fun move(itemId: String, toIndex: Int) = command { Command.QueueMove(it, itemId, toIndex.coerceAtLeast(0)) }
    suspend fun setRepeat(mode: RepeatMode) = command { Command.SetRepeat(it, mode) }
    suspend fun setTextTrack(trackId: String?) = command { Command.SetTextTrack(it, trackId) }
    suspend fun setVolume(level: Double) = command { Command.SetVolume(it, level.coerceIn(0.0, 1.0)) }

    /** Stop clears the receiver queue (spec F6), then ends the local session. */
    suspend fun stop(): SessionError? {
        val err = command { Command.Stop(it) }
        leave()
        return err
    }

    /** Sends one command. Returns null on success, or the error (also kept in the state for the UI). */
    suspend fun command(build: (String) -> Command): SessionError? {
        val conn = connection ?: return SessionError(AdapterException.Reason.UNREACHABLE, null)
        return try {
            conn.send(build(newCommandId()))
            _state.update { (it as? SessionState.Active)?.copy(lastError = null) ?: it }
            null
        } catch (e: AdapterException) {
            val err = SessionError(e.reason, e.detail)
            _state.update { (it as? SessionState.Active)?.copy(lastError = err) ?: it }
            err
        }
    }

    fun clearError() {
        _state.update { s ->
            when (s) {
                is SessionState.Active -> s.copy(lastError = null)
                is SessionState.Failed -> SessionState.Idle
                else -> s
            }
        }
    }

    /** Stops following the receiver without stopping playback. Local files stop being served. */
    suspend fun leave() = mutex.withLock { leaveLocked() }

    private suspend fun leaveLocked(stopServing: Boolean = true) {
        followJob?.cancel()
        followJob = null
        connection?.close()
        connection = null
        connectedTo = null
        if (stopServing) mediaHost.stop()
        _state.value = SessionState.Idle
    }
}
