package com.aidenlive.castle.data.network

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.net.Inet4Address

/** The LAN Castle can use: Wi-Fi or Ethernet with an IPv4 address. */
data class LocalNetwork(
    val network: Network,
    val address: Inet4Address,
    val prefixLength: Int,
    val validated: Boolean,
)

sealed interface NetworkStatus {
    /** No Wi-Fi or Ethernet. Mobile data cannot reach a TV. */
    data object NoLocalNetwork : NetworkStatus

    data class Connected(val lan: LocalNetwork) : NetworkStatus
}

/**
 * Follows the Wi-Fi/Ethernet network. When that network has no internet (common on a TV-only
 * or travel router), Android routes app traffic over mobile data and the LAN becomes
 * unreachable; Castle then binds the process to the Wi-Fi network so receivers stay reachable.
 */
class NetworkMonitor(context: Context, @Suppress("unused") private val scope: CoroutineScope) {
    private val cm = context.getSystemService(ConnectivityManager::class.java)
    private val _status = MutableStateFlow<NetworkStatus>(NetworkStatus.NoLocalNetwork)
    val status: StateFlow<NetworkStatus> = _status.asStateFlow()

    private val networks = LinkedHashMap<Network, Pair<NetworkCapabilities?, LinkProperties?>>()
    private var boundTo: Network? = null

    private val callback = object : ConnectivityManager.NetworkCallback() {
        override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) = update(network) { it.copy(first = caps) }
        override fun onLinkPropertiesChanged(network: Network, lp: LinkProperties) = update(network) { it.copy(second = lp) }
        override fun onLost(network: Network) {
            synchronized(networks) { networks.remove(network) }
            recompute()
        }
    }

    init {
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .addTransportType(NetworkCapabilities.TRANSPORT_ETHERNET)
            .build()
        cm.registerNetworkCallback(request, callback)
    }

    private fun update(network: Network, block: (Pair<NetworkCapabilities?, LinkProperties?>) -> Pair<NetworkCapabilities?, LinkProperties?>) {
        synchronized(networks) { networks[network] = block(networks[network] ?: (null to null)) }
        recompute()
    }

    private fun recompute() {
        val lan = synchronized(networks) {
            networks.entries.firstNotNullOfOrNull { (net, pair) ->
                val lp = pair.second ?: return@firstNotNullOfOrNull null
                val la = lp.linkAddresses.firstOrNull { it.address is Inet4Address } ?: return@firstNotNullOfOrNull null
                LocalNetwork(
                    network = net,
                    address = la.address as Inet4Address,
                    prefixLength = la.prefixLength,
                    validated = pair.first?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true,
                )
            }
        }
        val target = lan?.takeIf { !it.validated }?.network
        if (target != boundTo) {
            cm.bindProcessToNetwork(target)
            boundTo = target
        }
        _status.value = if (lan == null) NetworkStatus.NoLocalNetwork else NetworkStatus.Connected(lan)
    }

    val current: LocalNetwork? get() = (status.value as? NetworkStatus.Connected)?.lan
}
