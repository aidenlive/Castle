package com.aidenlive.castle.data.permission

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.content.ContextCompat
import com.aidenlive.castle.data.settings.SettingsRepository
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Android 17 local network permission (feasibility R5). Google Cast discovery does not need
 * it; SSDP, mDNS, the /24 sweep and the media server do. It is requested at the first scan for
 * non-Cast devices, with an explanation first.
 *
 * Gated on the device's SDK level so that bumping targetSdk to 37 is the only change needed.
 */
class LocalNetworkAccess(private val context: Context, private val settings: SettingsRepository) {
    enum class State {
        /** Below Android 17: nothing to ask. */
        NOT_REQUIRED,
        GRANTED,

        /** Not asked yet: show the explanation, then request. */
        NEEDS_REQUEST,

        /** Asked and refused: point to system settings. */
        DENIED,
    }

    private val _state = MutableStateFlow(State.NOT_REQUIRED)
    val state: StateFlow<State> = _state.asStateFlow()

    val required: Boolean get() = Build.VERSION.SDK_INT >= FIRST_SDK

    /** Re-reads the grant; call on start and after the permission dialog returns. */
    suspend fun refresh(): State {
        val s = when {
            !required -> State.NOT_REQUIRED
            ContextCompat.checkSelfPermission(context, PERMISSION) == PackageManager.PERMISSION_GRANTED -> State.GRANTED
            settings.localNetworkRequested() -> State.DENIED
            else -> State.NEEDS_REQUEST
        }
        _state.value = s
        return s
    }

    suspend fun onRequestResult(granted: Boolean) {
        settings.markLocalNetworkRequested()
        _state.value = if (granted) State.GRANTED else State.DENIED
    }

    val allowsLan: Boolean get() = state.value == State.NOT_REQUIRED || state.value == State.GRANTED

    companion object {
        /** Not in the SDK 36 stubs, so it is spelled out. */
        const val PERMISSION = "android.permission.ACCESS_LOCAL_NETWORK"
        const val FIRST_SDK = 37
    }
}
