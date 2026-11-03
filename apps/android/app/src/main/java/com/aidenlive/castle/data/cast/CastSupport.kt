package com.aidenlive.castle.data.cast

import android.content.Context
import com.aidenlive.castle.BuildConfig
import com.google.android.gms.cast.CastMediaControlIntent
import com.google.android.gms.cast.framework.CastContext
import com.google.android.gms.cast.framework.CastOptions
import com.google.android.gms.cast.framework.OptionsProvider
import com.google.android.gms.cast.framework.SessionProvider
import com.google.android.gms.cast.framework.media.CastMediaOptions
import androidx.mediarouter.media.MediaRouteSelector
import kotlinx.coroutines.suspendCancellableCoroutine
import java.util.concurrent.Executors
import kotlin.coroutines.resume

/**
 * Cast SDK options. Castle draws its own media notification and MediaSession for every
 * protocol, so the SDK's are turned off to avoid two notifications for one session.
 */
class CastOptionsProvider : OptionsProvider {
    override fun getCastOptions(context: Context): CastOptions =
        CastOptions.Builder()
            .setReceiverApplicationId(BuildConfig.CASTLE_CAST_APP_ID)
            .setCastMediaOptions(
                CastMediaOptions.Builder()
                    .setNotificationOptions(null)
                    .setMediaSessionEnabled(false)
                    .build(),
            )
            .setStopReceiverApplicationWhenEndingSession(true)
            .build()

    override fun getAdditionalSessionProviders(context: Context): List<SessionProvider>? = null
}

/** Lazily initialised [CastContext]; null when Google Play services can't provide Cast on this device. */
object CastContextHolder {
    @Volatile private var cached: CastContext? = null
    @Volatile private var failed = false
    private val executor = Executors.newSingleThreadExecutor()

    suspend fun get(context: Context): CastContext? {
        cached?.let { return it }
        if (failed) return null
        return suspendCancellableCoroutine { cont ->
            try {
                CastContext.getSharedInstance(context.applicationContext, executor)
                    .addOnSuccessListener { ctx -> cached = ctx; if (cont.isActive) cont.resume(ctx) }
                    .addOnFailureListener { failed = true; if (cont.isActive) cont.resume(null) }
            } catch (e: RuntimeException) {
                failed = true
                if (cont.isActive) cont.resume(null)
            }
        }
    }

    val selector: MediaRouteSelector by lazy {
        MediaRouteSelector.Builder()
            .addControlCategory(CastMediaControlIntent.categoryForCast(BuildConfig.CASTLE_CAST_APP_ID))
            .build()
    }
}
