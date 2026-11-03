package com.aidenlive.castle.data.discovery

import android.content.Context
import androidx.mediarouter.media.MediaRouter
import com.aidenlive.castle.core.crp.Capabilities
import com.aidenlive.castle.core.crp.Container
import com.aidenlive.castle.core.crp.Format
import com.aidenlive.castle.core.crp.Kind
import com.aidenlive.castle.core.crp.TextTrackFormat
import com.aidenlive.castle.core.receiver.Endpoint
import com.aidenlive.castle.core.receiver.Identity
import com.aidenlive.castle.core.receiver.Protocol
import com.aidenlive.castle.core.receiver.ReceiverKind
import com.aidenlive.castle.core.receiver.Sighting
import com.aidenlive.castle.data.cast.CastContextHolder
import com.google.android.gms.cast.CastDevice
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.flowOn

/**
 * Google Cast devices, through MediaRouter and the Cast SDK's route provider. Needs no
 * local network permission on Android 16+ (feasibility R5). Runs on the main thread, as
 * MediaRouter requires.
 */
class CastRouteSource(context: Context) {
    private val app = context.applicationContext

    fun events(): Flow<DiscoveryEvent> = callbackFlow {
        if (CastContextHolder.get(app) == null) {
            close() // Play services unavailable: Cast is simply absent from the list.
            return@callbackFlow
        }
        val router = MediaRouter.getInstance(app)
        val selector = CastContextHolder.selector
        val known = HashMap<String, Identity>()

        fun report(route: MediaRouter.RouteInfo) {
            if (route.isDefaultOrBluetooth || !route.matchesSelector(selector)) return
            val device = CastDevice.getFromBundle(route.extras) ?: return
            val group = device.hasCapability(CastDevice.CAPABILITY_MULTIZONE_GROUP)
            val host = if (group) null else device.inetAddress?.hostAddress
            val id = Identity.castId(device.deviceId)
            known[route.id] = id
            val video = device.hasCapability(CastDevice.CAPABILITY_VIDEO_OUT)
            trySend(
                DiscoveryEvent.Seen(
                    Sighting(
                        endpoint = Endpoint(
                            protocol = Protocol.CAST,
                            address = route.id,
                            capabilities = if (video) DEFAULT_MEDIA_RECEIVER else AUDIO_ONLY,
                            details = host?.let { mapOf(Endpoint.DETAIL_HOST to it) } ?: emptyMap(),
                        ),
                        identities = setOfNotNull(id, host?.let { Identity.host(it) }),
                        name = device.friendlyName ?: route.name,
                        model = device.modelName,
                        kind = if (video) ReceiverKind.CHROMECAST else ReceiverKind.OTHER,
                        seenAtMs = System.currentTimeMillis(),
                        ttlMs = Long.MAX_VALUE / 4, // removed by onRouteRemoved
                    ),
                ),
            )
        }

        val callback = object : MediaRouter.Callback() {
            override fun onRouteAdded(router: MediaRouter, route: MediaRouter.RouteInfo) = report(route)
            override fun onRouteChanged(router: MediaRouter, route: MediaRouter.RouteInfo) = report(route)
            override fun onRouteRemoved(router: MediaRouter, route: MediaRouter.RouteInfo) {
                known.remove(route.id)?.let { trySend(DiscoveryEvent.Gone(it)) }
            }
        }
        router.addCallback(selector, callback, MediaRouter.CALLBACK_FLAG_REQUEST_DISCOVERY)
        router.routes.forEach { report(it) }
        awaitClose { router.removeCallback(callback) }
    }.flowOn(Dispatchers.Main)

    companion object {
        /**
         * The Default Media Receiver's documented formats (ADR 0009). Codec support differs by
         * model (HEVC and VP9 only on newer devices), so codec lists are left unknown rather
         * than guessed; the receiver reports a playback error for a codec it can't decode.
         */
        val DEFAULT_MEDIA_RECEIVER = Capabilities(
            kinds = listOf(Kind.VIDEO, Kind.AUDIO, Kind.IMAGE),
            formats = listOf(Format.HLS, Format.DASH, Format.PROGRESSIVE),
            containers = listOf(Container.MP4, Container.WEBM, Container.TS, Container.MP3, Container.AAC, Container.FLAC, Container.WAV, Container.JPEG, Container.PNG, Container.GIF),
            textTrackFormats = listOf(TextTrackFormat.WEBVTT, TextTrackFormat.TTML),
            queue = true, seek = true, volume = true, requestHeaders = false,
        )

        val AUDIO_ONLY = DEFAULT_MEDIA_RECEIVER.copy(
            kinds = listOf(Kind.AUDIO),
            containers = listOf(Container.MP4, Container.MP3, Container.AAC, Container.FLAC, Container.WAV),
            textTrackFormats = emptyList(),
        )
    }
}
