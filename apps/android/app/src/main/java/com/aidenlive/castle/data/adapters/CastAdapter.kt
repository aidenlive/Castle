package com.aidenlive.castle.data.adapters

import android.content.Context
import android.net.Uri
import androidx.mediarouter.media.MediaRouter
import com.aidenlive.castle.core.crp.Capabilities
import com.aidenlive.castle.core.crp.Command
import com.aidenlive.castle.core.crp.Format
import com.aidenlive.castle.core.crp.Kind
import com.aidenlive.castle.core.crp.MediaItem
import com.aidenlive.castle.core.crp.PlaybackError
import com.aidenlive.castle.core.crp.PlaybackErrorCode
import com.aidenlive.castle.core.crp.PlaybackState
import com.aidenlive.castle.core.crp.QueuePosition
import com.aidenlive.castle.core.crp.RepeatMode
import com.aidenlive.castle.core.crp.Status
import com.aidenlive.castle.core.json.CrpJson
import com.aidenlive.castle.core.media.MimeTypes
import com.aidenlive.castle.core.receiver.Endpoint
import com.aidenlive.castle.core.receiver.Protocol
import com.aidenlive.castle.data.cast.CastContextHolder
import com.aidenlive.castle.data.discovery.CastRouteSource
import com.google.android.gms.cast.CastDevice
import com.google.android.gms.cast.MediaInfo
import com.google.android.gms.cast.MediaLoadRequestData
import com.google.android.gms.cast.MediaMetadata
import com.google.android.gms.cast.MediaQueueData
import com.google.android.gms.cast.MediaQueueItem
import com.google.android.gms.cast.MediaSeekOptions
import com.google.android.gms.cast.MediaStatus
import com.google.android.gms.cast.MediaTrack
import com.google.android.gms.cast.framework.SessionManager
import com.google.android.gms.cast.framework.SessionManagerListener
import com.google.android.gms.cast.framework.media.RemoteMediaClient
import com.google.android.gms.common.api.PendingResult
import com.google.android.gms.common.images.WebImage
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import org.json.JSONObject
import java.io.IOException
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import com.google.android.gms.cast.framework.CastSession as GmsCastSession

/**
 * Google Cast through the Default Media Receiver (ADR 0009). CRP commands map onto
 * [RemoteMediaClient]; the Cast queue is the native queue. All Cast SDK calls run on the
 * main thread.
 */
class CastAdapter(context: Context) : ReceiverAdapter {
    private val app = context.applicationContext
    override val protocol = Protocol.CAST

    override suspend fun connect(endpoint: Endpoint, receiverName: String): Connection = withContext(Dispatchers.Main) {
        val ctx = CastContextHolder.get(app) ?: throw AdapterException(AdapterException.Reason.CAST_UNAVAILABLE)
        val sm = ctx.sessionManager
        val router = MediaRouter.getInstance(app)
        val route = router.routes.firstOrNull { it.id == endpoint.address }
            ?: throw AdapterException(AdapterException.Reason.UNREACHABLE)
        val wantedDevice = CastDevice.getFromBundle(route.extras)?.deviceId
        val current = sm.currentCastSession
        val session = if (current != null && current.isConnected && current.castDevice?.deviceId == wantedDevice) {
            current
        } else {
            withTimeout(CONNECT_TIMEOUT_MS) { awaitSession(sm) { router.selectRoute(route) } }
        }
        val rmc = session.remoteMediaClient ?: throw AdapterException(AdapterException.Reason.RECEIVER_ERROR, "No media channel")
        CastConnection(sm, session, rmc, endpoint.capabilities ?: CastRouteSource.DEFAULT_MEDIA_RECEIVER)
    }

    private suspend fun awaitSession(sm: SessionManager, start: () -> Unit): GmsCastSession =
        suspendCancellableCoroutine { cont ->
            val listener = object : SessionManagerListener<GmsCastSession> {
                fun done(block: () -> Unit) {
                    sm.removeSessionManagerListener(this, GmsCastSession::class.java)
                    if (cont.isActive) block()
                }

                override fun onSessionStarted(session: GmsCastSession, sessionId: String) = done { cont.resume(session) }
                override fun onSessionResumed(session: GmsCastSession, wasSuspended: Boolean) = done { cont.resume(session) }
                override fun onSessionStartFailed(session: GmsCastSession, error: Int) =
                    done { cont.resumeWithException(AdapterException(AdapterException.Reason.UNREACHABLE, "Cast error $error")) }
                override fun onSessionResumeFailed(session: GmsCastSession, error: Int) =
                    done { cont.resumeWithException(AdapterException(AdapterException.Reason.UNREACHABLE, "Cast error $error")) }
                override fun onSessionStarting(session: GmsCastSession) = Unit
                override fun onSessionResuming(session: GmsCastSession, sessionId: String) = Unit
                override fun onSessionEnding(session: GmsCastSession) = Unit
                override fun onSessionEnded(session: GmsCastSession, error: Int) = Unit
                override fun onSessionSuspended(session: GmsCastSession, reason: Int) = Unit
            }
            sm.addSessionManagerListener(listener, GmsCastSession::class.java)
            cont.invokeOnCancellation { sm.removeSessionManagerListener(listener, GmsCastSession::class.java) }
            start()
        }

    private companion object {
        const val CONNECT_TIMEOUT_MS = 20_000L
    }
}

private class CastConnection(
    private val sm: SessionManager,
    private val session: GmsCastSession,
    private val rmc: RemoteMediaClient,
    override val capabilities: Capabilities,
) : Connection {
    private val _status = MutableStateFlow<Status?>(null)
    override val status: StateFlow<Status?> = _status.asStateFlow()
    private val _link = MutableStateFlow(LinkState.CONNECTED)
    override val link: StateFlow<LinkState> = _link.asStateFlow()
    override val controllerId: String? = null
    private var seq = 0L

    private val callback = object : RemoteMediaClient.Callback() {
        override fun onStatusUpdated() = rebuild(bumpSeq = true)
        override fun onQueueStatusUpdated() = rebuild(bumpSeq = true)
        override fun onMetadataUpdated() = rebuild(bumpSeq = true)
    }
    private val progress = RemoteMediaClient.ProgressListener { _, _ -> rebuild(bumpSeq = false) }

    private val sessionListener = object : SessionManagerListener<GmsCastSession> {
        override fun onSessionSuspended(s: GmsCastSession, reason: Int) { if (s == session) _link.value = LinkState.RECONNECTING }
        override fun onSessionResumed(s: GmsCastSession, wasSuspended: Boolean) { if (s == session) _link.value = LinkState.CONNECTED }
        override fun onSessionEnded(s: GmsCastSession, error: Int) { if (s == session) _link.value = LinkState.LOST }
        override fun onSessionStarting(s: GmsCastSession) = Unit
        override fun onSessionStarted(s: GmsCastSession, sessionId: String) = Unit
        override fun onSessionStartFailed(s: GmsCastSession, error: Int) = Unit
        override fun onSessionEnding(s: GmsCastSession) = Unit
        override fun onSessionResuming(s: GmsCastSession, sessionId: String) = Unit
        override fun onSessionResumeFailed(s: GmsCastSession, error: Int) = Unit
    }

    init {
        rmc.registerCallback(callback)
        rmc.addProgressListener(progress, 1_000)
        sm.addSessionManagerListener(sessionListener, GmsCastSession::class.java)
        rebuild(bumpSeq = true)
    }

    override suspend fun send(command: Command): Status = withContext(Dispatchers.Main) {
        when (command) {
            is Command.Load -> await(rmc.load(loadRequest(command)))
            is Command.Play -> await(rmc.play())
            is Command.Pause -> await(rmc.pause())
            is Command.Stop -> await(rmc.stop())
            is Command.Seek -> {
                val target = command.positionMs ?: (rmc.approximateStreamPosition + (command.deltaMs ?: 0)).coerceAtLeast(0)
                await(rmc.seek(MediaSeekOptions.Builder().setPosition(target).build()))
            }
            is Command.Next -> await(rmc.queueNext(null))
            is Command.Previous -> {
                if (rmc.approximateStreamPosition > 5_000) await(rmc.seek(MediaSeekOptions.Builder().setPosition(0).build()))
                else await(rmc.queuePrev(null))
            }
            is Command.Jump -> await(rmc.queueJumpToItem(castItemId(command.itemId), null))
            is Command.QueueAdd -> {
                val items = command.items.map { queueItem(it) }.toTypedArray()
                val before = if (command.position == QueuePosition.NEXT) nextCastItemId() else MediaQueueItem.INVALID_ITEM_ID
                await(rmc.queueInsertItems(items, before, null))
            }
            is Command.QueueRemove -> await(rmc.queueRemoveItems(command.itemIds.map { castItemId(it) }.toIntArray(), null))
            is Command.QueueMove -> await(rmc.queueMoveItemToNewIndex(castItemId(command.itemId), command.toIndex, null))
            is Command.SetRepeat -> await(rmc.queueSetRepeatMode(castRepeat(command.mode), null))
            is Command.SetTextTrack -> {
                val ids = command.trackId?.let { id ->
                    val idx = currentItem()?.textTracks?.indexOfFirst { it.id == id } ?: -1
                    if (idx < 0) throw AdapterException(AdapterException.Reason.NOT_FOUND, "No text track $id")
                    longArrayOf(idx + 1L)
                } ?: LongArray(0)
                await(rmc.setActiveMediaTracks(ids))
            }
            is Command.SetAudioTrack -> throw AdapterException(AdapterException.Reason.UNSUPPORTED_COMMAND)
            is Command.SetVolume -> try {
                session.volume = command.level
            } catch (e: IOException) {
                throw AdapterException(AdapterException.Reason.UNREACHABLE, e.message, e)
            }
        }
        rebuild(bumpSeq = true)
        _status.value ?: throw AdapterException(AdapterException.Reason.RECEIVER_ERROR)
    }

    override suspend fun close() = withContext(Dispatchers.Main) {
        rmc.unregisterCallback(callback)
        rmc.removeProgressListener(progress)
        sm.removeSessionManagerListener(sessionListener, GmsCastSession::class.java)
    }

    // ---------------------------------------------------------------- translation

    private fun loadRequest(c: Command.Load): MediaLoadRequestData {
        val queue = MediaQueueData.Builder()
            .setItems(c.items.map { queueItem(it) })
            .setStartIndex(c.startIndex ?: 0)
            .setRepeatMode(MediaStatus.REPEAT_MODE_REPEAT_OFF)
            .build()
        return MediaLoadRequestData.Builder()
            .setQueueData(queue)
            .setAutoplay(c.autoplay ?: true)
            .setCurrentTime(c.startPositionMs ?: 0)
            .build()
    }

    private fun queueItem(item: MediaItem): MediaQueueItem {
        val type = when (item.kind) {
            Kind.VIDEO -> MediaMetadata.MEDIA_TYPE_MOVIE
            Kind.AUDIO -> MediaMetadata.MEDIA_TYPE_MUSIC_TRACK
            Kind.IMAGE -> MediaMetadata.MEDIA_TYPE_PHOTO
        }
        val md = MediaMetadata(type).apply {
            putString(MediaMetadata.KEY_TITLE, item.title)
            item.subtitle?.let { putString(MediaMetadata.KEY_SUBTITLE, it) }
            item.artworkUrl?.let { addImage(WebImage(Uri.parse(it))) }
        }
        val tracks = item.textTracks.mapIndexed { i, t ->
            MediaTrack.Builder(i + 1L, MediaTrack.TYPE_TEXT)
                .setSubtype(MediaTrack.SUBTYPE_SUBTITLES)
                .setContentId(t.url)
                .setContentType(if (t.format.wire == "ttml") "application/ttml+xml" else "text/vtt")
                .setLanguage(t.language)
                .setName(t.label ?: t.language)
                .build()
        }
        val info = MediaInfo.Builder(item.url)
            .setStreamType(if (item.live) MediaInfo.STREAM_TYPE_LIVE else MediaInfo.STREAM_TYPE_BUFFERED)
            .setContentType(castContentType(item))
            .setMetadata(md)
            .apply { item.durationMs?.let { setStreamDuration(it) } }
            .setMediaTracks(tracks)
            .setCustomData(JSONObject().put(CUSTOM_ITEM, CrpJson.write(item.toJson())))
            .build()
        return MediaQueueItem.Builder(info)
            .setAutoplay(true)
            .apply { if (item.kind == Kind.IMAGE) setPlaybackDuration((item.imageDurationMs ?: 6_000) / 1000.0) }
            .build()
    }

    private fun castContentType(item: MediaItem) = when (item.format) {
        Format.HLS -> "application/x-mpegURL"
        Format.DASH -> MimeTypes.DASH
        Format.PROGRESSIVE -> MimeTypes.forItem(item)
    }

    private fun itemOf(q: MediaQueueItem): MediaItem? = try {
        q.media?.customData?.optString(CUSTOM_ITEM)?.takeIf { it.isNotEmpty() }?.let { MediaItem.decode(CrpJson.parse(it)) }
    } catch (_: Exception) {
        null
    }

    private fun queue(): List<Pair<Int, MediaItem>> =
        rmc.mediaStatus?.queueItems.orEmpty().mapNotNull { q -> itemOf(q)?.let { q.itemId to it } }

    private fun currentItem(): MediaItem? {
        val id = rmc.mediaStatus?.currentItemId ?: return null
        return queue().firstOrNull { it.first == id }?.second
    }

    private fun castItemId(crpId: String): Int =
        queue().firstOrNull { it.second.id == crpId }?.first ?: throw AdapterException(AdapterException.Reason.NOT_FOUND, "No queue item $crpId")

    private fun nextCastItemId(): Int {
        val q = queue()
        val cur = rmc.mediaStatus?.currentItemId ?: return MediaQueueItem.INVALID_ITEM_ID
        val i = q.indexOfFirst { it.first == cur }
        return q.getOrNull(i + 1)?.first ?: MediaQueueItem.INVALID_ITEM_ID
    }

    private fun castRepeat(m: RepeatMode) = when (m) {
        RepeatMode.OFF -> MediaStatus.REPEAT_MODE_REPEAT_OFF
        RepeatMode.ONE -> MediaStatus.REPEAT_MODE_REPEAT_SINGLE
        RepeatMode.ALL -> MediaStatus.REPEAT_MODE_REPEAT_ALL
    }

    private fun rebuild(bumpSeq: Boolean) {
        val ms = rmc.mediaStatus
        if (bumpSeq) seq++
        val q = queue()
        val curId = ms?.currentItemId
        val index = q.indexOfFirst { it.first == curId }.takeIf { it >= 0 }
        val current = index?.let { q[it].second }
        val state = when (ms?.playerState) {
            MediaStatus.PLAYER_STATE_PLAYING -> PlaybackState.PLAYING
            MediaStatus.PLAYER_STATE_PAUSED -> PlaybackState.PAUSED
            MediaStatus.PLAYER_STATE_BUFFERING -> PlaybackState.BUFFERING
            MediaStatus.PLAYER_STATE_LOADING -> PlaybackState.LOADING
            MediaStatus.PLAYER_STATE_IDLE -> when (ms?.idleReason) {
                MediaStatus.IDLE_REASON_FINISHED -> PlaybackState.ENDED
                MediaStatus.IDLE_REASON_ERROR -> PlaybackState.ERROR
                else -> PlaybackState.IDLE
            }
            else -> PlaybackState.IDLE
        }
        val duration = rmc.streamDuration.takeIf { it > 0 && current?.live != true }
        val active = ms?.activeTrackIds?.firstOrNull()
        _status.value = Status(
            seq = seq,
            state = state,
            positionMs = rmc.approximateStreamPosition.coerceAtLeast(0),
            durationMs = duration,
            live = current?.live,
            index = index,
            itemId = current?.id,
            queue = q.map { it.second }.take(200),
            repeat = when (ms?.queueRepeatMode) {
                MediaStatus.REPEAT_MODE_REPEAT_SINGLE -> RepeatMode.ONE
                MediaStatus.REPEAT_MODE_REPEAT_ALL, MediaStatus.REPEAT_MODE_REPEAT_ALL_AND_SHUFFLE -> RepeatMode.ALL
                else -> RepeatMode.OFF
            },
            textTrackId = active?.let { current?.textTracks?.getOrNull((it - 1).toInt())?.id },
            volume = runCatching { session.volume }.getOrNull()?.coerceIn(0.0, 1.0),
            error = if (state == PlaybackState.ERROR) {
                PlaybackError(PlaybackErrorCode.UNKNOWN, "The TV couldn't play this item.", current?.id)
            } else null,
            updatedAt = System.currentTimeMillis(),
        )
    }

    private suspend fun await(pending: PendingResult<RemoteMediaClient.MediaChannelResult>) {
        suspendCancellableCoroutine { cont ->
            pending.setResultCallback { r ->
                if (!cont.isActive) return@setResultCallback
                if (r.status.isSuccess) cont.resume(Unit)
                else cont.resumeWithException(AdapterException(AdapterException.Reason.RECEIVER_ERROR, r.status.statusMessage ?: "Cast status ${r.status.statusCode}"))
            }
        }
    }

    private companion object {
        const val CUSTOM_ITEM = "castleItem"
    }
}
