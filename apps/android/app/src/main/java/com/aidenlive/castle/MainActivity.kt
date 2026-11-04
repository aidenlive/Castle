package com.aidenlive.castle

import android.content.Intent
import android.graphics.Color as AndroidColor
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.aidenlive.castle.ui.AppViewModel
import com.aidenlive.castle.ui.CastleApp
import com.aidenlive.castle.ui.castleViewModel
import com.aidenlive.castle.ui.components.AppearanceCrossfade
import com.aidenlive.castle.ui.theme.CastleColors
import com.aidenlive.castle.ui.theme.CastleTheme
import com.aidenlive.castle.ui.theme.isLookDark

/** The only activity. Edge-to-edge; share-sheet and QR intents are routed through IncomingRequests. */
class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(AndroidColor.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.dark(AndroidColor.TRANSPARENT),
        )
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) container.incoming.offer(intent)
        setContent {
            val stored by container.appearance.appearance.collectAsStateWithLifecycle()
            val appearance = stored
            if (appearance == null) {
                // The appearance file is read in a few milliseconds; until then, the window's own black.
                Box(Modifier.fillMaxSize().background(CastleColors.dark.background))
                return@setContent
            }
            AppearanceCrossfade(appearance) { applied ->
                val dark = isLookDark(applied.look)
                LaunchedEffect(dark) {
                    // Status and navigation bar icons follow the look: light icons on Cinema, Signal and dark Gallery.
                    val style = if (dark) {
                        SystemBarStyle.dark(AndroidColor.TRANSPARENT)
                    } else {
                        SystemBarStyle.light(AndroidColor.TRANSPARENT, AndroidColor.TRANSPARENT)
                    }
                    enableEdgeToEdge(statusBarStyle = style, navigationBarStyle = style)
                }
                CastleTheme(look = applied.look, primary = applied.primary) {
                    val appVm = castleViewModel { AppViewModel(it.incoming, it.session) }
                    CastleApp(appVm)
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        container.incoming.offer(intent)
    }
}
