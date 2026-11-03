package com.aidenlive.castle.ui.pairing

import androidx.compose.runtime.Immutable
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.aidenlive.castle.R
import com.aidenlive.castle.core.crp.CrpFailure
import com.aidenlive.castle.core.crp.PairingLink
import com.aidenlive.castle.core.receiver.PairingState
import com.aidenlive.castle.core.receiver.Protocol
import com.aidenlive.castle.core.receiver.Receiver
import com.aidenlive.castle.data.adapters.RokuEcpLauncher
import com.aidenlive.castle.data.discovery.DiscoveryRepository
import com.aidenlive.castle.data.pairing.PairingRepository
import com.aidenlive.castle.ui.common.UiText
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

@Immutable
sealed interface PairUi {
    val name: String

    data class Launching(override val name: String) : PairUi
    data class ChannelProblem(override val name: String, val problem: Problem, val detail: String? = null) : PairUi {
        enum class Problem { LIMITED_MODE, NOT_INSTALLED, NO_ANSWER, FAILED }
    }
    data class Requesting(override val name: String) : PairUi
    data class EnterPin(
        override val name: String,
        val pin: String = "",
        val error: UiText? = null,
        val confirming: Boolean = false,
        /** Increments on each wrong PIN so the cells shake once per attempt. */
        val shake: Int = 0,
    ) : PairUi
    data class Expired(override val name: String, val text: UiText) : PairUi
    data class CodeConfirming(override val name: String) : PairUi
    data class Failed(override val name: String, val text: UiText) : PairUi
    data class Done(override val name: String, val receiverId: String) : PairUi
}

/** PIN pairing, QR code pairing, and launching the Roku channel first when needed (spec F2). */
class PairingViewModel(
    private val receiverId: String?,
    private val link: PairingLink?,
    private val discovery: DiscoveryRepository,
    private val pairing: PairingRepository,
) : ViewModel() {
    private val fallbackName = link?.name ?: discovery.find(receiverId ?: "")?.name ?: link?.host ?: "TV"
    private val _state = MutableStateFlow<PairUi>(PairUi.Requesting(fallbackName))
    val state: StateFlow<PairUi> = _state.asStateFlow()

    private var host: String? = null
    private var port: Int = 0
    private var pairingId: String? = null
    private var job: Job? = null

    init {
        begin()
    }

    fun begin() {
        job?.cancel()
        job = viewModelScope.launch {
            if (link != null) pairWithCode(link) else pairWithReceiver()
        }
    }

    private suspend fun pairWithCode(link: PairingLink) {
        val name = link.name ?: link.host
        _state.value = PairUi.CodeConfirming(name)
        _state.value = when (val r = pairing.confirmCode(link)) {
            is PairingRepository.ConfirmResult.Paired -> done(link.host, link.port, name)
            PairingRepository.ConfirmResult.Mismatch -> PairUi.Failed(name, UiText.res(R.string.pair_code_mismatch))
            PairingRepository.ConfirmResult.Expired -> PairUi.Failed(name, UiText.res(R.string.pair_code_expired))
            PairingRepository.ConfirmResult.Locked -> PairUi.Failed(name, UiText.res(R.string.pair_error_locked))
            is PairingRepository.ConfirmResult.Failed -> failure(name, r.failure, r.message)
        }
    }

    private suspend fun pairWithReceiver() {
        val r: Receiver = discovery.find(receiverId ?: "") ?: run {
            _state.value = PairUi.Failed(fallbackName, UiText.res(R.string.pair_error_unreachable, fallbackName))
            return
        }
        val crp = r.endpoint(Protocol.CRP)
        if (crp == null) {
            val ecp = r.endpoint(Protocol.ECP) ?: run {
                _state.value = PairUi.Failed(r.name, UiText.res(R.string.pair_error_unreachable, r.name))
                return
            }
            launchChannel(r.name, ecp.host ?: return)
            return
        }
        host = crp.host
        port = crp.port ?: 47630
        if (crp.pairing == PairingState.PAIRED || crp.pairing == PairingState.NONE) {
            _state.value = PairUi.Done(r.name, r.id)
            return
        }
        requestPin(r.name)
    }

    private suspend fun launchChannel(name: String, rokuHost: String) {
        _state.value = PairUi.Launching(name)
        when (val o = pairing.launcher.launch(rokuHost)) {
            is RokuEcpLauncher.Outcome.Ready -> {
                val rx = discovery.reportCrp(o.host, o.port)
                val crp = rx?.endpoint(Protocol.CRP)
                if (rx == null || crp == null) {
                    _state.value = PairUi.ChannelProblem(name, PairUi.ChannelProblem.Problem.NO_ANSWER)
                    return
                }
                host = o.host
                port = o.port
                if (crp.pairing == PairingState.REQUIRED) requestPin(rx.name) else _state.value = PairUi.Done(rx.name, rx.id)
            }
            RokuEcpLauncher.Outcome.LimitedMode -> _state.value = PairUi.ChannelProblem(name, PairUi.ChannelProblem.Problem.LIMITED_MODE)
            RokuEcpLauncher.Outcome.NotInstalled -> _state.value = PairUi.ChannelProblem(name, PairUi.ChannelProblem.Problem.NOT_INSTALLED)
            RokuEcpLauncher.Outcome.NoAnswer -> _state.value = PairUi.ChannelProblem(name, PairUi.ChannelProblem.Problem.NO_ANSWER)
            is RokuEcpLauncher.Outcome.Failed -> _state.value = PairUi.ChannelProblem(name, PairUi.ChannelProblem.Problem.FAILED, o.message)
        }
    }

    private suspend fun requestPin(name: String) {
        val h = host ?: return
        _state.value = PairUi.Requesting(name)
        _state.value = when (val s = pairing.start(h, port)) {
            is PairingRepository.StartResult.Started -> {
                pairingId = s.pairingId
                PairUi.EnterPin(name)
            }
            is PairingRepository.StartResult.Failed -> failure(name, s.failure, s.message)
        }
    }

    /** Digits only, at most 4; a full PIN is confirmed straight away. */
    fun onPinChange(value: String) {
        val cur = _state.value as? PairUi.EnterPin ?: return
        if (cur.confirming) return
        val pin = value.filter { it.isDigit() }.take(4)
        _state.value = cur.copy(pin = pin, error = if (pin.length < cur.pin.length) null else cur.error)
        if (pin.length == 4) confirm(pin)
    }

    private fun confirm(pin: String) {
        val h = host ?: return
        val id = pairingId ?: return
        val name = _state.value.name
        _state.value = (_state.value as PairUi.EnterPin).copy(confirming = true, error = null)
        job = viewModelScope.launch {
            _state.value = when (val r = pairing.confirmPin(h, port, id, pin)) {
                is PairingRepository.ConfirmResult.Paired -> done(h, port, name)
                // Wrong PIN: keep the value so the user can correct one digit (spec F2).
                PairingRepository.ConfirmResult.Mismatch -> {
                    val cur = _state.value as? PairUi.EnterPin ?: PairUi.EnterPin(name)
                    cur.copy(pin = pin, confirming = false, error = UiText.res(R.string.pair_error_mismatch), shake = cur.shake + 1)
                }
                PairingRepository.ConfirmResult.Expired -> PairUi.Expired(name, UiText.res(R.string.pair_error_expired))
                PairingRepository.ConfirmResult.Locked -> PairUi.Expired(name, UiText.res(R.string.pair_error_locked))
                is PairingRepository.ConfirmResult.Failed -> failure(name, r.failure, r.message)
            }
        }
    }

    /** "New PIN": a fresh pair/start replaces any pending one (crp-v1.md #3.1). */
    fun newPin() {
        job?.cancel()
        job = viewModelScope.launch { requestPin(_state.value.name) }
    }

    private suspend fun done(h: String, p: Int, name: String): PairUi {
        // Make sure the registry has the receiver (QR pairing may come before discovery finds it).
        val rx = discovery.reportCrp(h, p) ?: withTimeoutOrNull(2_000) { discovery.receivers.first { list -> list.any { r -> r.endpoints.any { it.host == h } } } }
            ?.firstOrNull { r -> r.endpoints.any { it.host == h } }
        return if (rx != null) PairUi.Done(rx.name, rx.id) else PairUi.Failed(name, UiText.res(R.string.pair_error_unreachable, name))
    }

    private fun failure(name: String, f: CrpFailure, message: String?): PairUi = when (f) {
        CrpFailure.UNREACHABLE -> PairUi.Failed(name, UiText.res(R.string.pair_error_unreachable, name))
        else -> PairUi.Failed(name, message?.let { UiText.Raw(it) } ?: UiText.res(R.string.pair_error_generic, f.name.lowercase().replace('_', ' ')))
    }
}
