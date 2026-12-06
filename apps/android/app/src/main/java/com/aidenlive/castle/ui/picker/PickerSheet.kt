package com.aidenlive.castle.ui.picker

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.aidenlive.castle.R
import com.aidenlive.castle.core.links.LinkLibrary
import com.aidenlive.castle.core.media.UrlResolver
import com.aidenlive.castle.ui.PendingShare
import com.aidenlive.castle.ui.common.resolve
import com.aidenlive.castle.ui.components.ButtonKind
import com.aidenlive.castle.ui.components.Caption
import com.aidenlive.castle.ui.components.CastleButton
import com.aidenlive.castle.ui.components.CastleCard
import com.aidenlive.castle.ui.components.CastleNotice
import com.aidenlive.castle.ui.components.CastleTextField
import com.aidenlive.castle.ui.components.Hairline
import com.aidenlive.castle.ui.components.LoadingLine
import com.aidenlive.castle.ui.components.NoticeTone
import com.aidenlive.castle.ui.components.NumberCell
import com.aidenlive.castle.ui.components.SheetTitle
import com.aidenlive.castle.ui.theme.CastleThemeExt

/** Sheet content (inside CastleSheet): choose what to cast — photos, files or a link. */
@Composable
fun PickerSheet(
    vm: PickerViewModel,
    pending: PendingShare?,
    onStarted: () -> Unit,
    onCancel: () -> Unit,
    onFindVideo: (String) -> Unit = {},
) {
    val state by vm.state.collectAsStateWithLifecycle()
    val library by vm.library.collectAsStateWithLifecycle()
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

    val linkActions = remember(vm) {
        LinkActions(
            onOpen = vm::openSaved,
            onToggleFavorite = vm::toggleFavorite,
            onRename = vm::renameFavorite,
            onRemoveRecent = vm::removeRecent,
            onMove = vm::moveFavorite,
        )
    }

    PickerContent(
        state = state,
        library = library,
        linkActions = linkActions,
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

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun PickerContent(
    state: PickerUi,
    library: LinkLibrary = LinkLibrary(),
    linkActions: LinkActions = LinkActions(),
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
    val c = CastleThemeExt.colors
    // Scrolls inside the sheet: the Link section can hold up to 100 recent links.
    Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(20.dp)) {
        SheetTitle(stringResource(R.string.picker_title, state.name))
        when (state) {
            is PickerUi.Choose -> Choose(state, library, linkActions, onPhotos, onFiles, onLink, onFindVideo)
            is PickerUi.Choices -> {
                Text(stringResource(R.string.picker_choose_version), color = c.textSecondary, fontSize = 16.sp)
                Column(verticalArrangement = Arrangement.spacedBy(if (CastleThemeExt.style.hairlines) 0.dp else 10.dp)) {
                    state.choices.forEachIndexed { i, choice ->
                        ChoiceRow(i, choice, state.name, onChoose)
                    }
                }
                Actions {
                    CastleButton(stringResource(R.string.back), onBack, kind = ButtonKind.SECONDARY)
                    state.pageUrl?.let { url ->
                        SaveLinkButton(library.isFavorite(url)) { linkActions.onToggleFavorite(url) }
                    }
                }
            }
            is PickerUi.NeedsBrowser -> {
                CastleNotice(stringResource(R.string.picker_needs_browser_title), UrlResolver.NEEDS_BROWSER_MESSAGE, NoticeTone.INFO)
                Actions {
                    CastleButton(stringResource(R.string.find_open), { onFindVideo(state.pageUrl) })
                    CastleButton(stringResource(R.string.back), onBack, kind = ButtonKind.SECONDARY)
                }
            }
            is PickerUi.ProtectedSite -> {
                CastleNotice(state.message, null, NoticeTone.WARNING)
                Actions {
                    CastleButton(stringResource(R.string.protected_open, state.siteName), { onOpenSite(state.url) })
                    SaveLinkButton(library.isFavorite(state.url)) { linkActions.onToggleFavorite(state.url) }
                    CastleButton(stringResource(R.string.back), onBack, kind = ButtonKind.SECONDARY)
                }
            }
            is PickerUi.Preparing -> LoadingLine(
                if (state.connecting) stringResource(R.string.picker_connecting, state.name) else stringResource(R.string.picker_preparing),
                Modifier.padding(vertical = 12.dp),
            )
            is PickerUi.Review -> {
                if (state.leftOut.isNotEmpty()) {
                    CastleNotice(pluralStringResource(R.plurals.send_left_out, state.leftOut.size, state.leftOut.size), null, NoticeTone.WARNING)
                    LeftOutList(state.leftOut)
                }
                if (state.subtitleWarning) Text(stringResource(R.string.send_warn_subtitles), color = c.textSecondary, fontSize = 15.sp)
                Actions {
                    CastleButton(stringResource(R.string.send_play_rest), onPlayRest)
                    CastleButton(stringResource(R.string.cancel), onCancel, kind = ButtonKind.SECONDARY)
                }
            }
            is PickerUi.Busy -> {
                CastleNotice(stringResource(R.string.busy_title, state.name), stringResource(R.string.busy_body), NoticeTone.WARNING)
                Actions {
                    CastleButton(stringResource(R.string.busy_replace), onReplace)
                    CastleButton(stringResource(R.string.busy_keep), onCancel, kind = ButtonKind.SECONDARY)
                }
            }
            is PickerUi.Failed -> {
                CastleNotice(state.text.resolve(), null, NoticeTone.ERROR)
                LeftOutList(state.leftOut)
                Actions {
                    CastleButton(stringResource(R.string.back), onBack)
                    CastleButton(stringResource(R.string.close), onCancel, kind = ButtonKind.SECONDARY)
                }
            }
            is PickerUi.Started -> LoadingLine(stringResource(R.string.picker_preparing))
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Actions(content: @Composable () -> Unit) {
    FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) { content() }
}

@Composable
private fun Choose(
    state: PickerUi.Choose,
    library: LinkLibrary,
    linkActions: LinkActions,
    onPhotos: () -> Unit,
    onFiles: () -> Unit,
    onLink: (String) -> Unit,
    onFindVideo: (String) -> Unit,
) {
    // Open on the Link section when there are links to come back to.
    var showLink by rememberSaveable { mutableStateOf(state.linkError != null || library.favorites.isNotEmpty() || library.recents.isNotEmpty()) }
    var link by rememberSaveable { mutableStateOf("") }
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.fillMaxWidth()) {
        SourceTile(R.drawable.ic_photo, stringResource(R.string.picker_photos), onPhotos, Modifier.weight(1f))
        SourceTile(R.drawable.ic_folder, stringResource(R.string.picker_files), onFiles, Modifier.weight(1f))
        SourceTile(R.drawable.ic_link, stringResource(R.string.picker_link), { showLink = true }, Modifier.weight(1f), selected = showLink)
    }
    if (showLink) {
        CastleTextField(
            value = link,
            onValueChange = { link = it.take(2048) },
            label = stringResource(R.string.link_label),
            placeholder = "https://",
            error = state.linkError?.resolve(),
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri, imeAction = ImeAction.Go),
            keyboardActions = KeyboardActions(onGo = { if (link.isNotBlank()) onLink(link) }),
            modifier = Modifier.fillMaxWidth(),
        )
        Actions {
            CastleButton(stringResource(R.string.link_play), { onLink(link) }, enabled = link.isNotBlank())
            // Straight to the in-app browser, for pages Castle can't read by itself (ADR 0011).
            CastleButton(stringResource(R.string.find_open), { onFindVideo(link) }, kind = ButtonKind.SECONDARY, enabled = link.isNotBlank())
        }
        // Favourites and Recent (ADR 0014): a tap runs the same flow as Play.
        LinkLists(library, linkActions, Modifier.padding(top = 4.dp))
    }
}

/** A media source as a tile: its glyph in a primary-tinted disc above the label. */
@Composable
private fun SourceTile(@DrawableRes icon: Int, label: String, onClick: () -> Unit, modifier: Modifier = Modifier, selected: Boolean = false) {
    val c = CastleThemeExt.colors
    CastleCard(
        onClick = onClick,
        border = if (selected) c.primary else null,
        color = if (CastleThemeExt.style.dark) c.surface2 else c.surface,
        modifier = modifier
            .heightIn(min = 104.dp)
            .clearAndSetSemantics {
                contentDescription = label
                role = Role.Button
                this.onClick { onClick(); true }
            },
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(10.dp),
            modifier = Modifier.fillMaxWidth().padding(vertical = 18.dp, horizontal = 8.dp),
        ) {
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier.size(44.dp).clip(CircleShape).background(c.primarySoft),
            ) {
                Icon(painterResource(icon), contentDescription = null, tint = c.primaryText, modifier = Modifier.size(22.dp))
            }
            Text(label, color = c.text, fontSize = 15.sp, fontWeight = FontWeight(500), textAlign = TextAlign.Center)
        }
    }
}

/** One stream in the link chooser: rank, label, where it comes from, and Play. */
@Composable
private fun ChoiceRow(index: Int, choice: StreamChoice, receiverName: String, onChoose: (Int) -> Unit) {
    val c = CastleThemeExt.colors
    val hairlines = CastleThemeExt.style.hairlines
    val body: @Composable () -> Unit = {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            NumberCell(index + 1, selected = index == 0 && choice.playsHere)
            Column(Modifier.weight(1f)) {
                if (index == 0 && choice.playsHere) Caption(stringResource(R.string.picker_best), color = c.primaryText)
                Text(choice.label.resolve(), color = c.text, fontSize = 16.sp, fontWeight = FontWeight(500))
                Text(
                    if (choice.playsHere) choice.detail else stringResource(R.string.picker_choice_unsupported, receiverName),
                    color = if (choice.playsHere) c.textMuted else c.warningText, fontSize = 13.sp, maxLines = 2, overflow = TextOverflow.Ellipsis,
                )
            }
            CastleButton(
                stringResource(R.string.link_play), { onChoose(index) },
                kind = if (choice.playsHere) ButtonKind.PRIMARY else ButtonKind.SECONDARY, height = 44.dp,
            )
        }
    }
    if (hairlines) {
        Column {
            Box(Modifier.padding(vertical = 14.dp)) { body() }
            Hairline()
        }
    } else {
        CastleCard(shape = RoundedCornerShape(CastleThemeExt.style.cardRadius), modifier = Modifier.fillMaxWidth()) {
            Box(Modifier.padding(14.dp)) { body() }
        }
    }
}

@Composable
private fun LeftOutList(items: List<LeftOut>) {
    val c = CastleThemeExt.colors
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        for (i in items.take(20)) {
            Column {
                Text(i.title, color = c.text, fontSize = 15.sp, fontWeight = FontWeight(500))
                Text(i.reason.resolve(), color = c.textSecondary, fontSize = 14.sp)
            }
        }
    }
}
