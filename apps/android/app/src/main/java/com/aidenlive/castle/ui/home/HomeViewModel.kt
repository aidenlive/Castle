package com.aidenlive.castle.ui.home

import androidx.compose.runtime.Immutable
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.aidenlive.castle.R
import com.aidenlive.castle.core.receiver.PairingState
import com.aidenlive.castle.core.receiver.Protocol
import com.aidenlive.castle.core.receiver.Readiness
import com.aidenlive.castle.core.receiver.Receiver
import com.aidenlive.castle.core.receiver.ReceiverKind
import com.aidenlive.castle.data.discovery.AddResult
import com.aidenlive.castle.data.discovery.DiscoveryRepository
import com.aidenlive.castle.data.discovery.ScanState
import com.aidenlive.castle.data.network.NetworkMonitor
import com.aidenlive.castle.data.network.NetworkStatus
import com.aidenlive.castle.data.permission.LocalNetworkAccess
import com.aidenlive.castle.data.session.CastSession
import com.aidenlive.castle.data.session.SessionState
import com.aidenlive.castle.data.settings.SettingsRepository
import com.aidenlive.castle.ui.common.UiText
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

enum class RowState { READY, PAIRED, NEEDS_PAIRING, NEEDS_CHANNEL, UNSUPPORTED, PLAYING }

@Immutable
data class ReceiverRowUi(val id: String, val name: String, val kind: ReceiverKind, val state: RowState, val protocol: Protocol?)

@Immutable
data class HomeUiState(
    val ready: List<ReceiverRowUi> = emptyList(),
    val nearby: List<ReceiverRowUi> = emptyList(),
    val scanning: Boolean = false,
    val showEmpty: Boolean = false,
    /** String resources, most likely cause first (spec F1). */
    val emptyCauses: List<Int> = emptyList(),
    val offline: Boolean = false,
    val lan: LocalNetworkAccess.State = LocalNetworkAccess.State.NOT_REQUIRED,
    val nowPlayingOn: String? = null,
    /** The receiver that is casting, and the title and id of what is on it (Cinema's hero card shows them). */
    val playingReceiverId: String? = null,
    val playingTitle: String? = null,
    val playingItemId: String? = null,
    /** The TV last chosen to cast to: the hero when nothing is playing. */
    val lastReceiverId: String? = null,
) {
    /** Every receiver, usable ones first. */
    val all: List<ReceiverRowUi> get() = ready + nearby
}

@Immutable
sealed interface AddAddressState {
    data object Idle : AddAddressState
    data object Checking : AddAddressState
    data class Error(val text: UiText) : AddAddressState
    data class Added(val receiverId: String) : AddAddressState
}

/** What tapping a row leads to. */
enum class RowAction { PICK_MEDIA, PAIR, LAUNCH_CHANNEL, EXPLAIN_AIRPLAY }

class HomeViewModel(
    private val discovery: DiscoveryRepository,
    network: NetworkMonitor,
    private val lanAccess: LocalNetworkAccess,
    session: CastSession,
    /** Remembers the last TV chosen; optional so tests can leave it out. */
    private val settings: SettingsRepository? = null,
) : ViewModel() {
    private val _address = MutableStateFlow<AddAddressState>(AddAddressState.Idle)
    val address: StateFlow<AddAddressState> = _address

    val state: StateFlow<HomeUiState> = combine(
        combine(discovery.receivers, discovery.scan, network.status, lanAccess.state, session.state) { receivers, scan, net, lan, s ->
            build(receivers, scan, net, lan, s)
        },
        settings?.lastReceiverId ?: flowOf(null),
    ) { ui, last -> ui.copy(lastReceiverId = last) }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), HomeUiState(scanning = true))

    private fun build(receivers: List<Receiver>, scan: ScanState, net: NetworkStatus, lan: LocalNetworkAccess.State, s: SessionState): HomeUiState {
        val playingId = (s as? SessionState.Active)?.receiverId
        val rows = receivers.map { r ->
            val readiness = discovery.readiness(r)
            val best = DiscoveryRepository.endpointFor(r)
            val st = when {
                r.id == playingId -> RowState.PLAYING
                readiness == Readiness.UNSUPPORTED -> RowState.UNSUPPORTED
                readiness == Readiness.NEEDS_CHANNEL -> RowState.NEEDS_CHANNEL
                readiness == Readiness.NEEDS_PAIRING -> RowState.NEEDS_PAIRING
                best?.pairing == PairingState.PAIRED -> RowState.PAIRED
                else -> RowState.READY
            }
            ReceiverRowUi(r.id, r.name, r.kind, st, best?.protocol)
        }
        val ready = rows.filter { it.state in setOf(RowState.READY, RowState.PAIRED, RowState.PLAYING) }
        val nearby = rows - ready.toSet()
        val offline = net is NetworkStatus.NoLocalNetwork
        val causes = buildList {
            add(R.string.cause_wifi)
            if (lan == LocalNetworkAccess.State.DENIED || lan == LocalNetworkAccess.State.NEEDS_REQUEST) add(R.string.cause_permission)
            add(R.string.cause_isolation)
            add(R.string.cause_off)
        }
        return HomeUiState(
            ready = ready,
            nearby = nearby,
            scanning = scan.scanning,
            showEmpty = rows.isEmpty() && scan.windowElapsed && !offline,
            emptyCauses = causes,
            offline = offline,
            lan = lan,
            nowPlayingOn = (s as? SessionState.Active)?.receiverName,
            playingReceiverId = playingId,
            playingTitle = (s as? SessionState.Active)?.status?.currentItem?.title,
            playingItemId = (s as? SessionState.Active)?.status?.currentItem?.id,
        )
    }

    fun onVisible() = discovery.acquire()
    fun onHidden() = discovery.release()
    fun refresh() = discovery.refresh()

    fun onLanPermissionResult(granted: Boolean) {
        viewModelScope.launch {
            lanAccess.onRequestResult(granted)
            if (granted) discovery.refresh()
        }
    }

    /** The person chose [row] to cast to: remembered for the next visit's hero card. */
    fun onChosen(row: ReceiverRowUi) {
        val store = settings ?: return
        viewModelScope.launch { store.setLastReceiverId(row.id) }
    }

    fun actionFor(row: ReceiverRowUi): RowAction = when (row.state) {
        RowState.READY, RowState.PAIRED, RowState.PLAYING -> RowAction.PICK_MEDIA
        RowState.NEEDS_PAIRING -> RowAction.PAIR
        RowState.NEEDS_CHANNEL -> RowAction.LAUNCH_CHANNEL
        RowState.UNSUPPORTED -> RowAction.EXPLAIN_AIRPLAY
    }

    fun addByAddress(text: String) {
        _address.value = AddAddressState.Checking
        viewModelScope.launch {
            _address.value = when (val r = discovery.addByAddress(text)) {
                AddResult.InvalidAddress -> AddAddressState.Error(UiText.res(R.string.address_error_invalid))
                is AddResult.NothingThere -> AddAddressState.Error(UiText.res(R.string.address_error_none, r.host))
                is AddResult.Added -> AddAddressState.Added(r.receiver.id)
            }
        }
    }

    fun resetAddress() = _address.update { AddAddressState.Idle }
}
