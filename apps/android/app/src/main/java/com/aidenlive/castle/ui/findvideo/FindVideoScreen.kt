package com.aidenlive.castle.ui.findvideo

import android.webkit.WebView
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.aidenlive.castle.R
import com.aidenlive.castle.core.media.UrlResolver
import com.aidenlive.castle.ui.common.Notice
import com.aidenlive.castle.ui.common.NoticeTone
import com.aidenlive.castle.ui.common.resolve
import com.aidenlive.castle.ui.theme.CastleSpace

/** Find video: the page on top, the streams it plays below (ADR 0011 step 3). */
@Composable
fun FindVideoRoute(vm: FindVideoViewModel, onClose: () -> Unit, onStarted: () -> Unit, modifier: Modifier = Modifier) {
    val state by vm.state.collectAsStateWithLifecycle()
    LaunchedEffect(state.started) { if (state.started) onStarted() }
    var web by remember { mutableStateOf<WebView?>(null) }
    var canGoBack by remember { mutableStateOf(false) }
    BackHandler(enabled = canGoBack) { web?.goBack() }

    FindVideoScreen(
        state = state,
        onClose = onClose,
        onCast = vm::cast,
        onReplace = vm::replace,
        onKeep = vm::keep,
        onDismissMessage = vm::messageShown,
        modifier = modifier,
        page = { m ->
            AndroidView(
                factory = { ctx ->
                    FindVideoBrowser.create(ctx, vm) { canGoBack = it }.also {
                        web = it
                        it.loadUrl(vm.startUrl)
                    }
                },
                onRelease = { it.stopLoading(); it.destroy(); web = null },
                modifier = m,
            )
        },
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun FindVideoScreen(
    state: FindVideoUi,
    onClose: () -> Unit,
    onCast: (String) -> Unit,
    onReplace: () -> Unit,
    onKeep: () -> Unit,
    onDismissMessage: () -> Unit,
    modifier: Modifier = Modifier,
    page: @Composable (Modifier) -> Unit,
) {
    Scaffold(
        modifier = modifier,
        topBar = {
            TopAppBar(
                title = {
                    Column {
                        Text(stringResource(R.string.find_title), style = MaterialTheme.typography.titleMedium)
                        Text(
                            state.pageTitle ?: state.pageUrl, style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis,
                        )
                    }
                },
                navigationIcon = { IconButton(onClick = onClose) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = stringResource(R.string.close)) } },
                colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.background),
            )
        },
        containerColor = MaterialTheme.colorScheme.background,
    ) { padding ->
        Column(Modifier.padding(padding).fillMaxSize()) {
            page(Modifier.weight(1f).fillMaxWidth())
            StreamsPanel(state, onCast, onReplace, onKeep, onDismissMessage)
        }
    }
}

@Composable
private fun StreamsPanel(state: FindVideoUi, onCast: (String) -> Unit, onReplace: () -> Unit, onKeep: () -> Unit, onDismissMessage: () -> Unit) {
    Surface(color = MaterialTheme.colorScheme.surfaceContainer, tonalElevation = 2.dp, modifier = Modifier.fillMaxWidth()) {
        Column(
            Modifier
                .heightIn(max = 320.dp)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = CastleSpace.s5, vertical = CastleSpace.s4)
                .semantics { liveRegion = LiveRegionMode.Polite },
            verticalArrangement = Arrangement.spacedBy(CastleSpace.s3),
        ) {
            state.message?.let { msg ->
                Notice(msg.resolve(), null, NoticeTone.ERROR) {
                    TextButton(onClick = onDismissMessage, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.ok)) }
                }
            }
            if (state.busy) {
                Notice(stringResource(R.string.busy_title, state.receiverName), stringResource(R.string.busy_body), NoticeTone.WARNING) {
                    Button(onClick = onReplace, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.busy_replace)) }
                    OutlinedButton(onClick = onKeep, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.busy_keep)) }
                }
            }
            when {
                state.pageProtected -> Notice(UrlResolver.PROTECTED_MESSAGE, stringResource(R.string.find_protected_body), NoticeTone.WARNING)
                state.streams.isEmpty() -> Column(verticalArrangement = Arrangement.spacedBy(CastleSpace.s1)) {
                    Text(stringResource(R.string.find_empty_title), style = MaterialTheme.typography.titleMedium)
                    Text(
                        stringResource(R.string.find_empty_body, state.receiverName), style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                else -> {
                    Text(
                        pluralStringResource(R.plurals.find_found, state.streams.size, state.streams.size, state.receiverName),
                        style = MaterialTheme.typography.titleMedium,
                    )
                    for (s in state.streams) StreamRowView(s, sending = state.sending, onCast = onCast)
                }
            }
        }
    }
}

@Composable
private fun StreamRowView(row: StreamRow, sending: String?, onCast: (String) -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
        Column(Modifier.weight(1f).padding(end = CastleSpace.s3)) {
            Text(row.label.resolve(), style = MaterialTheme.typography.bodyLarge)
            Text(
                row.detail, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1, overflow = TextOverflow.Ellipsis,
            )
        }
        if (sending == row.url) {
            CircularProgressIndicator(Modifier.size(24.dp), strokeWidth = 2.dp)
        } else {
            Button(onClick = { onCast(row.url) }, enabled = sending == null, modifier = Modifier.heightIn(min = 48.dp)) {
                Text(stringResource(R.string.find_cast))
            }
        }
    }
}
