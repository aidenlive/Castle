package com.aidenlive.castle

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import com.aidenlive.castle.ui.AppViewModel
import com.aidenlive.castle.ui.CastleApp
import com.aidenlive.castle.ui.castleViewModel
import com.aidenlive.castle.ui.theme.CastleTheme

/** The only activity. Edge-to-edge; share-sheet and QR intents are routed through IncomingRequests. */
class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) container.incoming.offer(intent)
        setContent {
            CastleTheme {
                val appVm = castleViewModel { AppViewModel(it.incoming, it.session) }
                CastleApp(appVm)
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        container.incoming.offer(intent)
    }
}
