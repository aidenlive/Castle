package com.aidenlive.castle.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import com.aidenlive.castle.BuildConfig
import com.aidenlive.castle.R
import com.aidenlive.castle.data.browser.BrowserData
import com.aidenlive.castle.data.pairing.PairedReceiver
import com.aidenlive.castle.data.pairing.PairingRepository
import com.aidenlive.castle.data.pairing.PairingStore
import com.aidenlive.castle.data.settings.Appearance
import com.aidenlive.castle.data.settings.AppearanceRepository
import com.aidenlive.castle.data.settings.Look
import com.aidenlive.castle.data.settings.SettingsRepository
import com.aidenlive.castle.ui.components.ButtonKind
import com.aidenlive.castle.ui.components.Caption
import com.aidenlive.castle.ui.components.CastleButton
import com.aidenlive.castle.ui.components.CastleCard
import com.aidenlive.castle.ui.components.CastleChip
import com.aidenlive.castle.ui.components.CastleIconButton
import com.aidenlive.castle.ui.components.CastleMark
import com.aidenlive.castle.ui.components.CastleTextField
import com.aidenlive.castle.ui.components.Hairline
import com.aidenlive.castle.ui.theme.CastlePrimaryOptions
import com.aidenlive.castle.ui.theme.CastleThemeExt
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

@Immutable
data class SettingsUi(
    val paired: List<PairedReceiver> = emptyList(),
    val senderName: String = "",
    val photoSeconds: Int = SettingsRepository.DEFAULT_PHOTO_SECONDS,
    val version: String = BuildConfig.VERSION_NAME,
    /** Find video's cookies and site data were just cleared. */
    val browserCleared: Boolean = false,
    /** Settings › Appearance (ADR 0013). */
    val look: Look = Look.CINEMA,
    val primary: String = CastlePrimaryOptions.DEFAULT,
)

class SettingsViewModel(
    store: PairingStore,
    private val pairing: PairingRepository,
    private val settings: SettingsRepository,
    private val browserData: BrowserData? = null,
    private val appearance: AppearanceRepository? = null,
) : ViewModel() {
    private val browserCleared = MutableStateFlow(false)

    val state: StateFlow<SettingsUi> = combine(
        store.paired,
        settings.settings,
        browserCleared,
        appearance?.appearance ?: flowOf(null),
    ) { p, s, cleared, a ->
        val look = a ?: Appearance()
        SettingsUi(
            paired = p, senderName = s.senderName, photoSeconds = s.photoSeconds, browserCleared = cleared,
            look = look.look, primary = look.primary,
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), SettingsUi())

    /** Settings → "Clear browser data": Find video's cookies, storage and cache (ADR 0011). */
    fun clearBrowserData() {
        val data = browserData ?: return
        viewModelScope.launch {
            data.clear()
            browserCleared.value = true
        }
    }

    fun forget(r: PairedReceiver) {
        viewModelScope.launch { pairing.forget(r) }
    }

    fun setName(name: String) {
        if (name.isNotBlank()) viewModelScope.launch { settings.setSenderName(name) }
    }

    fun setPhotoSeconds(s: Int) {
        viewModelScope.launch { settings.setPhotoSeconds(s) }
    }

    /** Applies at once: the theme cross-fades to the new look. */
    fun setLook(look: Look) {
        appearance?.setLook(look)
    }

    fun setPrimary(family: String) {
        appearance?.setPrimary(family)
    }
}

@Composable
fun SettingsRoute(vm: SettingsViewModel, onBack: () -> Unit) {
    val state by vm.state.collectAsStateWithLifecycle()
    SettingsScreen(state, onBack, vm::forget, vm::setName, vm::setPhotoSeconds, vm::clearBrowserData, vm::setLook, vm::setPrimary)
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SettingsScreen(
    state: SettingsUi,
    onBack: () -> Unit,
    onForget: (PairedReceiver) -> Unit,
    onName: (String) -> Unit,
    onPhotoSeconds: (Int) -> Unit,
    onClearBrowserData: () -> Unit = {},
    onLook: (Look) -> Unit = {},
    onPrimary: (String) -> Unit = {},
) {
    val c = CastleThemeExt.colors
    Column(
        Modifier
            .fillMaxSize()
            .background(c.background)
            .windowInsetsPadding(WindowInsets.safeDrawing)
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 24.dp)
            .padding(bottom = 48.dp),
        verticalArrangement = Arrangement.spacedBy(28.dp),
    ) {
        Column {
            CastleIconButton(painterResource(R.drawable.ic_back), stringResource(R.string.back), onBack, modifier = Modifier.padding(top = 8.dp))
            Text(
                stringResource(R.string.settings), style = CastleThemeExt.style.screenTitle, color = c.text,
                modifier = Modifier.padding(top = 16.dp).semantics { heading() },
            )
        }

        Section(stringResource(R.string.settings_appearance)) {
            Text(stringResource(R.string.settings_look), color = c.text, fontSize = 17.sp, fontWeight = FontWeight(500))
            AppearanceSection(state.look, state.primary, onLook, onPrimary)
            Text(stringResource(R.string.settings_colour_note), color = c.textMuted, fontSize = 13.sp, lineHeight = 18.sp)
        }

        Section(stringResource(R.string.settings_paired)) {
            if (state.paired.isEmpty()) {
                Text(stringResource(R.string.settings_paired_none), color = c.textSecondary, fontSize = 15.sp, lineHeight = 21.sp)
            }
            state.paired.forEachIndexed { i, r ->
                if (i > 0) Hairline()
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth().heightIn(min = 56.dp)) {
                    Column(Modifier.weight(1f)) {
                        Text(r.name, color = c.text, fontSize = 16.sp, fontWeight = FontWeight(500))
                        Text(r.host, color = c.textMuted, fontSize = 13.sp)
                    }
                    CastleButton(
                        stringResource(R.string.settings_forget), { onForget(r) }, kind = ButtonKind.DANGER, height = 40.dp,
                        contentDescription = stringResource(R.string.settings_forget_cd, r.name),
                    )
                }
            }
        }

        Section(stringResource(R.string.settings_phone_name)) {
            var name by rememberSaveable(state.senderName) { mutableStateOf(state.senderName) }
            CastleTextField(
                value = name,
                onValueChange = { name = it.take(100) },
                label = stringResource(R.string.settings_phone_name),
                modifier = Modifier.fillMaxWidth(),
            )
            CastleButton(
                stringResource(R.string.settings_save), { onName(name) }, kind = ButtonKind.SECONDARY,
                enabled = name.isNotBlank() && name != state.senderName, height = 44.dp,
            )
        }

        Section(stringResource(R.string.settings_photo_time)) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.selectableGroup()) {
                for (s in SettingsRepository.PHOTO_CHOICES) {
                    CastleChip(stringResource(R.string.settings_photo_seconds, s), selected = state.photoSeconds == s, onClick = { onPhotoSeconds(s) })
                }
            }
        }

        Section(stringResource(R.string.settings_browser)) {
            Text(stringResource(R.string.settings_browser_body), color = c.textSecondary, fontSize = 15.sp, lineHeight = 21.sp)
            CastleButton(
                stringResource(if (state.browserCleared) R.string.settings_browser_cleared else R.string.settings_clear_browser),
                onClearBrowserData, kind = ButtonKind.SECONDARY, enabled = !state.browserCleared, height = 44.dp,
            )
        }

        Section(stringResource(R.string.settings_about)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                CastleMark(size = 36.dp)
                Column(Modifier.padding(start = 14.dp)) {
                    Text(stringResource(R.string.app_name), color = c.text, fontSize = 17.sp, fontWeight = FontWeight(500))
                    Text(stringResource(R.string.settings_version, state.version), color = c.textMuted, fontSize = 13.sp)
                }
            }
            Text(stringResource(R.string.settings_privacy), color = c.textSecondary, fontSize = 15.sp, lineHeight = 21.sp)
        }
    }
}

/**
 * A settings group: a mono caption heading, then its content — in a card (Cinema, Signal)
 * or under a hairline (Gallery).
 */
@Composable
private fun Section(title: String, content: @Composable () -> Unit) {
    val style = CastleThemeExt.style
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (style.hairlines) Hairline()
        Caption(title, heading = true)
        if (style.hairlines) {
            Column(verticalArrangement = Arrangement.spacedBy(14.dp)) { content() }
        } else {
            CastleCard(modifier = Modifier.fillMaxWidth()) {
                Column(Modifier.padding(20.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) { content() }
            }
        }
    }
}
