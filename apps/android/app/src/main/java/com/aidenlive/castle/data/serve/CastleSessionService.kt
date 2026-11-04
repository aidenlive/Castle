package com.aidenlive.castle.data.serve

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.net.wifi.WifiManager
import android.os.Build
import android.os.PowerManager
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleService
import androidx.lifecycle.lifecycleScope
import com.aidenlive.castle.MainActivity
import com.aidenlive.castle.R
import com.aidenlive.castle.container
import com.aidenlive.castle.core.crp.PlaybackState
import com.aidenlive.castle.data.session.SessionState
import com.aidenlive.castle.ui.theme.CastlePrimaryOptions
import androidx.compose.ui.graphics.toArgb
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import android.media.session.PlaybackState as PlatformPlaybackState

/**
 * Foreground service (type `mediaPlayback`) for an active session: keeps the process, the
 * local media server, a Wi-Fi lock and a partial wake lock alive while the phone serves a
 * file (feasibility R6), and shows the media notification with MediaSession controls (spec F4).
 */
class CastleSessionService : LifecycleService() {
    private lateinit var mediaSession: MediaSession
    private var wifiLock: WifiManager.WifiLock? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var inForeground = false

    private val session get() = applicationContext.container.session

    override fun onCreate() {
        super.onCreate()
        createChannel()
        mediaSession = MediaSession(this, "Castle").apply {
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() = run { lifecycleScope.launch { session.play() }; Unit }
                override fun onPause() = run { lifecycleScope.launch { session.pause() }; Unit }
                override fun onSkipToNext() = run { lifecycleScope.launch { session.next() }; Unit }
                override fun onSkipToPrevious() = run { lifecycleScope.launch { session.previous() }; Unit }
                override fun onFastForward() = run { lifecycleScope.launch { session.seekBy(30_000) }; Unit }
                override fun onRewind() = run { lifecycleScope.launch { session.seekBy(-10_000) }; Unit }
                override fun onSeekTo(pos: Long) = run { lifecycleScope.launch { session.seekTo(pos) }; Unit }
                override fun onStop() = run { lifecycleScope.launch { session.stop() }; Unit }
            })
            isActive = true
        }
        lifecycleScope.launch {
            session.state.collectLatest { render(it) }
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        super.onStartCommand(intent, flags, startId)
        // startForeground must follow startForegroundService promptly, before any state arrives.
        if (!inForeground) {
            ServiceCompat.startForeground(
                this, NOTIFICATION_ID, buildNotification(getString(R.string.notif_title_fallback), null, false, false),
                if (Build.VERSION.SDK_INT >= 29) ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK else 0,
            )
            inForeground = true
            val now = session.state.value
            if (now is SessionState.Idle || now is SessionState.Failed) {
                stopSelfCleanly()
                return START_NOT_STICKY
            }
        }
        when (intent?.action) {
            ACTION_PLAY -> lifecycleScope.launch { session.play() }
            ACTION_PAUSE -> lifecycleScope.launch { session.pause() }
            ACTION_NEXT -> lifecycleScope.launch { session.next() }
            ACTION_PREVIOUS -> lifecycleScope.launch { session.previous() }
            ACTION_STOP -> lifecycleScope.launch { session.stop() }
        }
        return START_NOT_STICKY
    }

    private fun render(state: SessionState) {
        when (state) {
            is SessionState.Idle, is SessionState.Failed -> {
                // Before startForeground the service may not stop (FGS contract); onStartCommand re-checks.
                if (inForeground) stopSelfCleanly()
                return
            }
            is SessionState.Connecting -> Unit
            is SessionState.Active -> {
                val s = state.status
                val item = s?.currentItem
                val playing = s?.state == PlaybackState.PLAYING || s?.state == PlaybackState.BUFFERING
                holdLocks(state.hasLocalItems)
                mediaSession.setMetadata(
                    MediaMetadata.Builder()
                        .putString(MediaMetadata.METADATA_KEY_TITLE, item?.title ?: getString(R.string.notif_title_fallback))
                        .putString(MediaMetadata.METADATA_KEY_ARTIST, getString(R.string.notif_text, state.receiverName))
                        .putLong(MediaMetadata.METADATA_KEY_DURATION, s?.durationMs ?: -1L)
                        .build(),
                )
                val ps = when (s?.state) {
                    PlaybackState.PLAYING -> PlatformPlaybackState.STATE_PLAYING
                    PlaybackState.PAUSED -> PlatformPlaybackState.STATE_PAUSED
                    PlaybackState.BUFFERING, PlaybackState.LOADING -> PlatformPlaybackState.STATE_BUFFERING
                    PlaybackState.ERROR -> PlatformPlaybackState.STATE_ERROR
                    else -> PlatformPlaybackState.STATE_STOPPED
                }
                val seekable = state.capabilities.seek && s?.live != true
                mediaSession.setPlaybackState(
                    PlatformPlaybackState.Builder()
                        .setActions(
                            PlatformPlaybackState.ACTION_PLAY or PlatformPlaybackState.ACTION_PAUSE or PlatformPlaybackState.ACTION_PLAY_PAUSE or
                                PlatformPlaybackState.ACTION_STOP or PlatformPlaybackState.ACTION_SKIP_TO_NEXT or PlatformPlaybackState.ACTION_SKIP_TO_PREVIOUS or
                                (if (seekable) PlatformPlaybackState.ACTION_SEEK_TO or PlatformPlaybackState.ACTION_FAST_FORWARD or PlatformPlaybackState.ACTION_REWIND else 0L),
                        )
                        .setState(ps, s?.positionMs ?: 0L, if (s?.state == PlaybackState.PLAYING) 1f else 0f, android.os.SystemClock.elapsedRealtime())
                        .build(),
                )
                val n = buildNotification(item?.title ?: getString(R.string.notif_title_fallback), state.receiverName, playing, state.hasLocalItems)
                // Android 13+: without the grant the session still runs; the notification just isn't shown.
                if (Build.VERSION.SDK_INT < 33 ||
                    ContextCompat.checkSelfPermission(this, android.Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
                ) {
                    getSystemService(NotificationManager::class.java).notify(NOTIFICATION_ID, n)
                }
            }
        }
    }

    private fun buildNotification(title: String, receiverName: String?, playing: Boolean, serving: Boolean): Notification {
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        fun action(icon: Int, label: Int, action: String) = Notification.Action.Builder(
            Icon.createWithResource(this, icon), getString(label),
            PendingIntent.getService(this, action.hashCode(), Intent(this, CastleSessionService::class.java).setAction(action), PendingIntent.FLAG_IMMUTABLE),
        ).build()
        val text = buildString {
            receiverName?.let { append(getString(R.string.notif_text, it)) }
            if (serving) {
                if (isNotEmpty()) append(" · ")
                append(getString(R.string.notif_serving))
            }
        }
        // The accent follows the person's primary colour (ADR 0012); the small icon is the monochrome mark.
        val accent = (CastlePrimaryOptions.light[applicationContext.container.appearance.current.primary]
            ?: CastlePrimaryOptions.light.getValue(CastlePrimaryOptions.DEFAULT)).primary.toArgb()
        return Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setColor(accent)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(open)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_TRANSPORT)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .addAction(action(R.drawable.ic_skip_previous, R.string.np_previous, ACTION_PREVIOUS))
            .addAction(
                if (playing) action(R.drawable.ic_pause, R.string.np_pause, ACTION_PAUSE)
                else action(R.drawable.ic_play, R.string.np_play, ACTION_PLAY),
            )
            .addAction(action(R.drawable.ic_skip_next, R.string.np_next, ACTION_NEXT))
            .addAction(action(R.drawable.ic_stop, R.string.np_stop, ACTION_STOP))
            .setStyle(Notification.MediaStyle().setMediaSession(mediaSession.sessionToken).setShowActionsInCompactView(0, 1, 2))
            .build()
    }

    @Suppress("DEPRECATION")
    private fun holdLocks(serving: Boolean) {
        if (serving) {
            if (wifiLock == null) {
                val wm = applicationContext.getSystemService(WifiManager::class.java)
                // HIGH_PERF keeps the radio out of power save while the TV reads from the phone.
                wifiLock = wm?.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "castle:serve")?.apply { setReferenceCounted(false); acquire() }
            }
            if (wakeLock == null) {
                val pm = getSystemService(PowerManager::class.java)
                wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "castle:serve").apply { setReferenceCounted(false); acquire(WAKE_TIMEOUT_MS) }
            } else {
                wakeLock?.acquire(WAKE_TIMEOUT_MS) // extend while the session lasts
            }
        } else {
            releaseLocks()
        }
    }

    private fun releaseLocks() {
        wifiLock?.takeIf { it.isHeld }?.release()
        wifiLock = null
        wakeLock?.takeIf { it.isHeld }?.release()
        wakeLock = null
    }

    private fun stopSelfCleanly() {
        releaseLocks()
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        inForeground = false
        stopSelf()
    }

    override fun onDestroy() {
        releaseLocks()
        mediaSession.release()
        super.onDestroy()
    }

    private fun createChannel() {
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, getString(R.string.notif_channel), NotificationManager.IMPORTANCE_LOW).apply {
                description = getString(R.string.notif_channel_desc)
                setShowBadge(false)
            },
        )
    }

    companion object {
        private const val CHANNEL_ID = "casting"
        private const val NOTIFICATION_ID = 47631
        private const val WAKE_TIMEOUT_MS = 4 * 60 * 60_000L
        private const val ACTION_PLAY = "com.aidenlive.castle.PLAY"
        private const val ACTION_PAUSE = "com.aidenlive.castle.PAUSE"
        private const val ACTION_NEXT = "com.aidenlive.castle.NEXT"
        private const val ACTION_PREVIOUS = "com.aidenlive.castle.PREVIOUS"
        private const val ACTION_STOP = "com.aidenlive.castle.STOP"

        /** Called from a user action while the app is in the foreground (FGS start rules). */
        fun start(context: Context) {
            try {
                ContextCompat.startForegroundService(context, Intent(context, CastleSessionService::class.java))
            } catch (e: IllegalStateException) {
                // Android 12+ refuses a start from the background (ForegroundServiceStartNotAllowedException);
                // the session still works while Castle is open.
            }
        }
    }
}
