package com.aidenlive.castle.ui.picker

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.annotation.DrawableRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.aidenlive.castle.R
import com.aidenlive.castle.core.media.UrlResolver
import com.aidenlive.castle.ui.PendingShare
import com.aidenlive.castle.ui.common.Notice
import com.aidenlive.castle.ui.common.NoticeTone
import com.aidenlive.castle.ui.common.resolve
import com.aidenlive.castle.ui.theme.CastleSpace

@Composable
fun PickerSheet(
    vm: PickerViewModel,
    pending: PendingShare?,
    onStarted: () -> Unit,
    onCancel: () -> Unit,
    onFindVideo: (String) -> Unit = {},
) {
    val state by vm.state.collectAsStateWithLifecycle()
    var sentPending by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(pending) {
        if (pending != null && !sentPending) {
            sentPending = true
            vm.sendShared(pending)
        }
    }
    LaunchedEffect(state) {
        val s = state
        if (s is PickerUi.Started) onStarted()
        // A shared link whose page needs a browser opens straight into Find video (ADR 0011).
        if (s is PickerUi.NeedsBrowser && s.autoOpen) onFindVideo(s.pageUrl)
    }
    val context = LocalContext.current

    val photos = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(MAX_ITEMS)) { vm.onPicked(it) }
    val files = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { vm.onPicked(it) }

    PickerContent(
        state = state,
        onPhotos = { photos.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageAndVideo)) },
        onFiles = { files.launch(arrayOf("video/*", "audio/*", "image/*")) },
        onLink = vm::onLink,
        onPlayRest = vm::playRest,
        onReplace = vm::replace,
        onBack = vm::back,
        onCancel = onCancel,
        onChoose = vm::onChoose,
        onFindVideo = { text -> vm.findVideoUrl(text)?.let(onFindVideo) },
        onOpenSite = { url ->
            // The site's own app if it handles the link (app links), else the browser.
            try {
                context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addCategory(Intent.CATEGORY_BROWSABLE))
            } catch (_: ActivityNotFoundException) {
            }
        },
    )
}

private const val MAX_ITEMS = 100

@Composable
fun PickerContent(
    state: PickerUi,
    onPhotos: () -> Unit,
    onFiles: () -> Unit,
    onLink: (String) -> Unit,
    onPlayRest: () -> Unit,
    onReplace: () -> Unit,
    onBack: () -> Unit,
    onCancel: () -> Unit,
    onChoose: (Int) -> Unit = {},
    onFindVideo: (String) -> Unit = {},
    onOpenSite: (String) -> Unit = {},
) {
    Column(
        Modifier.padding(horizontal = CastleSpace.s5).padding(bottom = CastleSpace.s7),
        verticalArrangement = Arrangement.spacedBy(CastleSpace.s4),
    ) {
        Text(stringResource(R.string.picker_title, state.name), style = MaterialTheme.typography.headlineSmall)
        when (state) {
            is PickerUi.Choose -> Choose(state, onPhotos, onFiles, onLink, onFindVideo)
            is PickerUi.Choices -> {
                Text(stringResource(R.string.picker_choose_version), style = MaterialTheme.typography.titleMedium)
                state.choices.forEachIndexed { i, c ->
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                        Column(Modifier.weight(1f).padding(end = CastleSpace.s3)) {
                            Text(c.label.resolve(), style = MaterialTheme.typography.bodyLarge)
                            Text(
                                if (c.playsHere) c.detail else stringResource(R.string.picker_choice_unsupported, state.name),
                                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1,
                            )
                        }
                        if (c.playsHere) {
                            Button(onClick = { onChoose(i) }, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.link_play)) }
                        } else {
                            OutlinedButton(onClick = { onChoose(i) }, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.link_play)) }
                        }
                    }
                }
                OutlinedButton(onClick = onBack, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.back)) }
            }
            is PickerUi.NeedsBrowser -> {
                Notice(stringResource(R.string.picker_needs_browser_title), UrlResolver.NEEDS_BROWSER_MESSAGE, NoticeTone.INFO)
                Row(horizontalArrangement = Arrangement.spacedBy(CastleSpace.s2)) {
                    Button(onClick = { onFindVideo(state.pageUrl) }, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.find_open)) }
                    OutlinedButton(onClick = onBack, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.back)) }
                }
            }
            is PickerUi.ProtectedSite -> {
                Notice(state.message, null, NoticeTone.WARNING)
                Row(horizontalArrangement = Arrangement.spacedBy(CastleSpace.s2)) {
                    Button(onClick = { onOpenSite(state.url) }, modifier = Modifier.heightIn(min = 48.dp)) {
                        Text(stringResource(R.string.protected_open, state.siteName))
                    }
                    OutlinedButton(onClick = onBack, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.back)) }
                }
            }
            is PickerUi.Preparing -> Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite }) {
                CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
                Spacer(Modifier.width(CastleSpace.s3))
                Text(
                    if (state.connecting) stringResource(R.string.picker_connecting, state.name) else stringResource(R.string.picker_preparing),
                    style = MaterialTheme.typography.bodyLarge,
                )
            }
            is PickerUi.Review -> {
                if (state.leftOut.isNotEmpty()) {
                    Notice(pluralStringResource(R.plurals.send_left_out, state.leftOut.size, state.leftOut.size), null, NoticeTone.WARNING)
                    LeftOutList(state.leftOut)
                }
                if (state.subtitleWarning) Text(stringResource(R.string.send_warn_subtitles), style = MaterialTheme.typography.bodyMedium)
                Row(horizontalArrangement = Arrangement.spacedBy(CastleSpace.s2)) {
                    Button(onClick = onPlayRest, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.send_play_rest)) }
                    OutlinedButton(onClick = onCancel, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.cancel)) }
                }
            }
            is PickerUi.Busy -> {
                Notice(stringResource(R.string.busy_title, state.name), stringResource(R.string.busy_body), NoticeTone.WARNING)
                Row(horizontalArrangement = Arrangement.spacedBy(CastleSpace.s2)) {
                    Button(onClick = onReplace, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.busy_replace)) }
                    OutlinedButton(onClick = onCancel, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.busy_keep)) }
                }
            }
            is PickerUi.Failed -> {
                Notice(state.text.resolve(), null, NoticeTone.ERROR)
                LeftOutList(state.leftOut)
                Row(horizontalArrangement = Arrangement.spacedBy(CastleSpace.s2)) {
                    Button(onClick = onBack, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.back)) }
                    OutlinedButton(onClick = onCancel, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.close)) }
                }
            }
            is PickerUi.Started -> Unit
        }
    }
}

@Composable
private fun Choose(state: PickerUi.Choose, onPhotos: () -> Unit, onFiles: () -> Unit, onLink: (String) -> Unit, onFindVideo: (String) -> Unit) {
    var showLink by rememberSaveable { mutableStateOf(state.linkError != null) }
    var link by rememberSaveable { mutableStateOf("") }
    Row(horizontalArrangement = Arrangement.spacedBy(CastleSpace.s2), modifier = Modifier.fillMaxWidth()) {
        SourceButton(R.drawable.ic_photo, stringResource(R.string.picker_photos), onPhotos, Modifier.weight(1f))
        SourceButton(R.drawable.ic_folder, stringResource(R.string.picker_files), onFiles, Modifier.weight(1f))
        SourceButton(R.drawable.ic_link, stringResource(R.string.picker_link), { showLink = true }, Modifier.weight(1f))
    }
    if (showLink) {
        OutlinedTextField(
            value = link,
            onValueChange = { link = it.take(2048) },
            label = { Text(stringResource(R.string.link_label)) },
            placeholder = { Text("https://") },
            singleLine = true,
            isError = state.linkError != null,
            supportingText = state.linkError?.let { e -> { Text(e.resolve()) } },
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri, imeAction = ImeAction.Go),
            keyboardActions = KeyboardActions(onGo = { onLink(link) }),
            modifier = Modifier.fillMaxWidth(),
        )
        Row(horizontalArrangement = Arrangement.spacedBy(CastleSpace.s2)) {
            Button(onClick = { onLink(link) }, enabled = link.isNotBlank(), modifier = Modifier.heightIn(min = 48.dp)) {
                Text(stringResource(R.string.link_play))
            }
            // Straight to the in-app browser, for pages Castle can't read by itself (ADR 0011).
            OutlinedButton(onClick = { onFindVideo(link) }, enabled = link.isNotBlank(), modifier = Modifier.heightIn(min = 48.dp)) {
                Text(stringResource(R.string.find_open))
            }
        }
    }
}

@Composable
private fun SourceButton(@DrawableRes icon: Int, label: String, onClick: () -> Unit, modifier: Modifier = Modifier) {
    FilledTonalButton(onClick = onClick, modifier = modifier.heightIn(min = 72.dp), shape = MaterialTheme.shapes.medium) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Icon(painterResource(icon), contentDescription = null)
            Text(label, style = MaterialTheme.typography.labelLarge)
        }
    }
}

@Composable
private fun LeftOutList(items: List<LeftOut>) {
    Column(verticalArrangement = Arrangement.spacedBy(CastleSpace.s2)) {
        for (i in items.take(20)) {
            Column {
                Text(i.title, style = MaterialTheme.typography.titleSmall)
                Text(i.reason.resolve(), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}
