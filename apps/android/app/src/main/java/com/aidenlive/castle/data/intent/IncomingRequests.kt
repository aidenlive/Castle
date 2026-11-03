package com.aidenlive.castle.data.intent

import android.content.Intent
import android.net.Uri
import android.os.Build
import com.aidenlive.castle.core.crp.PairingLink
import com.aidenlive.castle.core.media.UrlResolver
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** Something another app or the camera handed to Castle. */
sealed interface IncomingRequest {
    /** `castle://pair?…` from the TV's QR code. */
    data class Pair(val link: PairingLink) : IncomingRequest

    /** Files from the share sheet, to cast once the user picks a TV. */
    data class ShareFiles(val uris: List<Uri>) : IncomingRequest

    /** A URL from the share sheet. */
    data class ShareLink(val url: String) : IncomingRequest

    /** The intent carried nothing Castle can use; [reason] is for the UI. */
    data class Unusable(val reason: Reason) : IncomingRequest {
        enum class Reason { BAD_PAIR_LINK, NO_LINK_IN_TEXT, NOTHING_SHARED }
    }
}

/** Holds the most recent incoming request until the UI consumes it. */
class IncomingRequests {
    private val _pending = MutableStateFlow<IncomingRequest?>(null)
    val pending: StateFlow<IncomingRequest?> = _pending.asStateFlow()

    fun offer(intent: Intent?) {
        parse(intent)?.let { _pending.value = it }
    }

    fun consume(request: IncomingRequest) {
        _pending.compareAndSet(request, null)
    }

    companion object {
        fun parse(intent: Intent?): IncomingRequest? {
            intent ?: return null
            return when (intent.action) {
                Intent.ACTION_VIEW -> {
                    val data = intent.dataString ?: return null
                    if (!data.startsWith("castle:", ignoreCase = true)) return null
                    PairingLink.parse(data)?.let { IncomingRequest.Pair(it) }
                        ?: IncomingRequest.Unusable(IncomingRequest.Unusable.Reason.BAD_PAIR_LINK)
                }
                Intent.ACTION_SEND -> {
                    val stream = intent.streamExtra()
                    when {
                        stream != null -> IncomingRequest.ShareFiles(listOf(stream))
                        intent.type?.startsWith("text/") == true -> {
                            val text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString().orEmpty()
                            UrlResolver.extractUrl(text)?.let { IncomingRequest.ShareLink(it) }
                                ?: IncomingRequest.Unusable(IncomingRequest.Unusable.Reason.NO_LINK_IN_TEXT)
                        }
                        else -> IncomingRequest.Unusable(IncomingRequest.Unusable.Reason.NOTHING_SHARED)
                    }
                }
                Intent.ACTION_SEND_MULTIPLE -> {
                    val list = intent.streamListExtra()
                    if (list.isEmpty()) IncomingRequest.Unusable(IncomingRequest.Unusable.Reason.NOTHING_SHARED) else IncomingRequest.ShareFiles(list)
                }
                else -> null
            }
        }

        private fun Intent.streamExtra(): Uri? =
            if (Build.VERSION.SDK_INT >= 33) getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            else @Suppress("DEPRECATION") (getParcelableExtra(Intent.EXTRA_STREAM) as? Uri)

        private fun Intent.streamListExtra(): List<Uri> =
            if (Build.VERSION.SDK_INT >= 33) getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java).orEmpty()
            else @Suppress("DEPRECATION") getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM).orEmpty()
    }
}
