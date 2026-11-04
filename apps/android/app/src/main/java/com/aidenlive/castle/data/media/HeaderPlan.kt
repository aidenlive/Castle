package com.aidenlive.castle.data.media

import com.aidenlive.castle.core.crp.Capabilities
import com.aidenlive.castle.core.crp.Format
import com.aidenlive.castle.core.crp.MediaItem
import com.aidenlive.castle.core.receiver.Protocol

/**
 * How a web stream's request headers reach the TV (ADR 0011, Consequences):
 * CRP receivers send them; DLNA renderers get progressive files through the phone's relay;
 * Google Cast's Default Media Receiver can't send them at all. A stream that plays without
 * its headers is sent without them, so it works everywhere.
 */
sealed interface HeaderPlan {
    /** Send [item]; check it against [caps] (which may count the phone's relay as header support). */
    data class Send(val item: MediaItem, val caps: Capabilities) : HeaderPlan

    /** The stream needs headers and the receiver is Google Cast. */
    data object CastCannot : HeaderPlan

    /** The stream needs headers and this receiver can't get them (a DLNA TV and an HLS/DASH stream). */
    data object TvCannot : HeaderPlan

    companion object {
        suspend fun decide(
            protocol: Protocol?,
            caps: Capabilities,
            item: MediaItem,
            needsHeaders: suspend (MediaItem) -> Boolean,
        ): HeaderPlan {
            if (item.headers.isEmpty() || caps.requestHeaders == true) return Send(item, caps)
            if (!needsHeaders(item)) return Send(item.copy(headers = emptyMap()), caps)
            return when {
                protocol == Protocol.DLNA && item.format == Format.PROGRESSIVE -> Send(item, caps.copy(requestHeaders = true))
                protocol == Protocol.CAST -> CastCannot
                else -> TvCannot
            }
        }
    }
}
