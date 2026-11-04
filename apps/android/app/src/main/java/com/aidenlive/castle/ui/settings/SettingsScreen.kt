package com.aidenlive.castle.ui.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import com.aidenlive.castle.BuildConfig
import com.aidenlive.castle.R
import com.aidenlive.castle.data.browser.BrowserData
import com.aidenlive.castle.data.pairing.PairedReceiver
import com.aidenlive.castle.data.pairing.PairingRepository
import com.aidenlive.castle.data.pairing.PairingStore
import com.aidenlive.castle.data.settings.SettingsRepository
import com.aidenlive.castle.ui.common.SectionLabel
import com.aidenlive.castle.ui.theme.CastleSpace
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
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
)

class SettingsViewModel(
    store: PairingStore,
    private val pairing: PairingRepository,
    private val settings: SettingsRepository,
    private val browserData: BrowserData? = null,
) : ViewModel() {
    private val browserCleared = MutableStateFlow(false)

    val state: StateFlow<SettingsUi> = combine(store.paired, settings.settings, browserCleared) { p, s, cleared ->
        SettingsUi(paired = p, senderName = s.senderName, photoSeconds = s.photoSeconds, browserCleared = cleared)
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
}

@Composable
fun SettingsRoute(vm: SettingsViewModel, onBack: () -> Unit) {
    val state by vm.state.collectAsStateWithLifecycle()
    SettingsScreen(state, onBack, vm::forget, vm::setName, vm::setPhotoSeconds, vm::clearBrowserData)
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun SettingsScreen(
    state: SettingsUi,
    onBack: () -> Unit,
    onForget: (PairedReceiver) -> Unit,
    onName: (String) -> Unit,
    onPhotoSeconds: (Int) -> Unit,
    onClearBrowserData: () -> Unit = {},
) {
    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(stringResource(R.string.settings)) },
                navigationIcon = { IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = stringResource(R.string.back)) } },
                colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.background),
            )
        },
        containerColor = MaterialTheme.colorScheme.background,
    ) { padding ->
        Column(
            Modifier.padding(padding).fillMaxSize().verticalScroll(rememberScrollState()).padding(bottom = CastleSpace.s8),
            verticalArrangement = Arrangement.spacedBy(CastleSpace.s2),
        ) {
            SectionLabel(stringResource(R.string.settings_paired))
            if (state.paired.isEmpty()) {
                Text(
                    stringResource(R.string.settings_paired_none), style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(horizontal = CastleSpace.s5),
                )
            }
            for (r in state.paired) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(start = CastleSpace.s5, end = CastleSpace.s3),
                ) {
                    Column(Modifier.weight(1f)) {
                        Text(r.name, style = MaterialTheme.typography.bodyLarge)
                        Text(r.host, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    val cd = stringResource(R.string.settings_forget_cd, r.name)
                    TextButton(onClick = { onForget(r) }, modifier = Modifier.heightIn(min = 48.dp).semantics { contentDescription = cd }) {
                        Text(stringResource(R.string.settings_forget))
                    }
                }
            }

            SectionLabel(stringResource(R.string.settings_phone_name))
            var name by rememberSaveable(state.senderName) { mutableStateOf(state.senderName) }
            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(horizontal = CastleSpace.s5)) {
                OutlinedTextField(value = name, onValueChange = { name = it.take(100) }, singleLine = true, modifier = Modifier.weight(1f))
                OutlinedButton(
                    onClick = { onName(name) }, enabled = name.isNotBlank() && name != state.senderName,
                    modifier = Modifier.padding(start = CastleSpace.s2).heightIn(min = 48.dp),
                ) { Text(stringResource(R.string.settings_save)) }
            }

            SectionLabel(stringResource(R.string.settings_photo_time))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(CastleSpace.s2), modifier = Modifier.padding(horizontal = CastleSpace.s5)) {
                for (s in SettingsRepository.PHOTO_CHOICES) {
                    FilterChip(
                        selected = state.photoSeconds == s,
                        onClick = { onPhotoSeconds(s) },
                        label = { Text(stringResource(R.string.settings_photo_seconds, s)) },
                        modifier = Modifier.heightIn(min = 48.dp),
                    )
                }
            }

            SectionLabel(stringResource(R.string.settings_browser))
            Column(Modifier.padding(horizontal = CastleSpace.s5), verticalArrangement = Arrangement.spacedBy(CastleSpace.s2)) {
                Text(
                    stringResource(R.string.settings_browser_body), style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                OutlinedButton(onClick = onClearBrowserData, enabled = !state.browserCleared, modifier = Modifier.heightIn(min = 48.dp)) {
                    Text(stringResource(if (state.browserCleared) R.string.settings_browser_cleared else R.string.settings_clear_browser))
                }
            }

            SectionLabel(stringResource(R.string.settings_about))
            Column(Modifier.padding(horizontal = CastleSpace.s5), verticalArrangement = Arrangement.spacedBy(CastleSpace.s1)) {
                Text(stringResource(R.string.settings_version, state.version), style = MaterialTheme.typography.bodyLarge)
                Text(stringResource(R.string.settings_privacy), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}
