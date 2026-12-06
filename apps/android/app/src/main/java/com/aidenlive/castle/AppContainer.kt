package com.aidenlive.castle

import android.content.Context
import com.aidenlive.castle.core.receiver.Protocol
import com.aidenlive.castle.data.adapters.CastAdapter
import com.aidenlive.castle.data.adapters.CrpAdapter
import com.aidenlive.castle.data.adapters.DlnaAdapter
import com.aidenlive.castle.data.adapters.ReceiverAdapter
import com.aidenlive.castle.data.adapters.RokuEcpLauncher
import com.aidenlive.castle.data.browser.BrowserData
import com.aidenlive.castle.data.discovery.CastRouteSource
import com.aidenlive.castle.data.discovery.DiscoveryRepository
import com.aidenlive.castle.data.discovery.NsdSource
import com.aidenlive.castle.data.discovery.SsdpSource
import com.aidenlive.castle.data.discovery.SweepSource
import com.aidenlive.castle.data.discovery.EndpointProber
import com.aidenlive.castle.data.intent.IncomingRequests
import com.aidenlive.castle.data.links.LinksRepository
import com.aidenlive.castle.data.media.ArtworkLoader
import com.aidenlive.castle.data.media.MediaResolver
import com.aidenlive.castle.data.network.NetworkMonitor
import com.aidenlive.castle.data.pairing.DataStorePairingStore
import com.aidenlive.castle.data.pairing.KeystoreCipher
import com.aidenlive.castle.data.pairing.PairingRepository
import com.aidenlive.castle.data.pairing.PairingStore
import com.aidenlive.castle.data.permission.LocalNetworkAccess
import com.aidenlive.castle.data.serve.LocalMediaHost
import com.aidenlive.castle.data.session.CastSession
import com.aidenlive.castle.data.settings.AppearanceRepository
import com.aidenlive.castle.data.settings.SettingsRepository
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import java.io.File

/** Manual dependency container. Every object here lives as long as the process. */
class AppContainer(context: Context) {
    private val app = context.applicationContext

    /** Application scope for work that outlives a screen (discovery, the cast session). */
    val appScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    val settings = SettingsRepository(app)

    /** Look and primary colour (ADR 0012, 0013), read by the theme and the media notification. */
    val appearance = AppearanceRepository(app, appScope)
    val network = NetworkMonitor(app, appScope)
    val localNetworkAccess = LocalNetworkAccess(app, settings)
    val pairingStore: PairingStore = DataStorePairingStore(app, KeystoreCipher())
    val incoming = IncomingRequests()

    private val prober = EndpointProber()
    val discovery = DiscoveryRepository(
        scope = appScope,
        network = network,
        localNetworkAccess = localNetworkAccess,
        pairingStore = pairingStore,
        castSource = CastRouteSource(app),
        lanSources = listOf(NsdSource(app, prober), SsdpSource(app, prober), SweepSource(prober)),
        prober = prober,
    )

    val rokuLauncher = RokuEcpLauncher()
    val pairing = PairingRepository(pairingStore, settings, rokuLauncher)

    val mediaHost = LocalMediaHost(app, network)
    val mediaResolver = MediaResolver(app, mediaHost)
    val artwork = ArtworkLoader(app, mediaHost)

    /** Find video's WebView data (ADR 0011), clearable in Settings. */
    val browserData = BrowserData(app)

    /** Recent links and favourites (ADR 0014): `files/links.json`, separate from browser data. */
    val links = LinksRepository(File(app.filesDir, LinksRepository.FILE_NAME), appScope)

    private val adapters: Map<Protocol, ReceiverAdapter> = mapOf(
        Protocol.CRP to CrpAdapter(pairingStore, settings),
        Protocol.CAST to CastAdapter(app),
        Protocol.DLNA to DlnaAdapter(settings, relay = mediaHost::relayed),
    )

    val session = CastSession(app, appScope, adapters, mediaHost, settings)
}

val Context.container: AppContainer get() = (applicationContext as CastleApplication).container
