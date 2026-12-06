package com.aidenlive.castle.ui.picker

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.aidenlive.castle.R
import com.aidenlive.castle.core.links.FavoriteLink
import com.aidenlive.castle.core.links.LinkLibrary
import com.aidenlive.castle.core.links.LinkNormalizer
import com.aidenlive.castle.core.links.RecentLink
import com.aidenlive.castle.ui.common.relativeTime
import com.aidenlive.castle.ui.common.resolve
import com.aidenlive.castle.ui.components.ButtonKind
import com.aidenlive.castle.ui.components.Caption
import com.aidenlive.castle.ui.components.CastleButton
import com.aidenlive.castle.ui.components.CastleCard
import com.aidenlive.castle.ui.components.CastleDialog
import com.aidenlive.castle.ui.components.CastleIconButton
import com.aidenlive.castle.ui.components.CastleMenu
import com.aidenlive.castle.ui.components.CastleMenuItem
import com.aidenlive.castle.ui.components.CastleTextField
import com.aidenlive.castle.ui.components.Hairline
import com.aidenlive.castle.ui.components.WordButton
import com.aidenlive.castle.ui.theme.CastleThemeExt

/** What the link lists can ask for (ADR 0014). Tapping a row runs the normal link flow ([onOpen]). */
@Immutable
class LinkActions(
    val onOpen: (String) -> Unit = {},
    val onToggleFavorite: (String) -> Unit = {},
    val onRename: (String, String) -> Unit = { _, _ -> },
    val onRemoveRecent: (String) -> Unit = {},
    val onMove: (String, Int) -> Unit = { _, _ -> },
)

/**
 * The Link section's lists, under the link field: **Favourites** (the person's order,
 * reorderable in Edit) then **Recent** (newest first). Each row opens the link; its menu
 * offers Favourite / Unfavourite, Rename (favourites), Copy link and Remove.
 */
@Composable
fun LinkLists(library: LinkLibrary, actions: LinkActions, modifier: Modifier = Modifier) {
    val c = CastleThemeExt.colors
    var editMode by rememberSaveable { mutableStateOf(false) }
    var renaming by rememberSaveable { mutableStateOf<String?>(null) }
    val context = LocalContext.current

    // "2 h ago" is worked out when the lists change; the sheet is short-lived.
    val now = remember(library) { System.currentTimeMillis() }
    val favorites = library.favorites
    val editing = editMode && favorites.size > 1

    Column(modifier, verticalArrangement = Arrangement.spacedBy(20.dp)) {
        if (favorites.isNotEmpty()) {
            Column {
                SectionHeader(stringResource(R.string.links_favorites)) {
                    if (favorites.size > 1) {
                        WordButton(
                            stringResource(if (editing) R.string.links_done else R.string.links_edit),
                            { editMode = !editing },
                            color = c.primaryText, fontSize = 15,
                        )
                    }
                }
                LinkGroup {
                    favorites.forEachIndexed { i, f ->
                        if (i > 0) Separator()
                        FavoriteRow(
                            f, i, favorites.size, editing, actions,
                            onRename = { renaming = f.url },
                            onCopy = { copy(context, f.url) },
                        )
                    }
                }
            }
        }

        Column {
            SectionHeader(stringResource(R.string.links_recent)) {}
            if (library.recents.isEmpty()) {
                Column(Modifier.padding(vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(stringResource(R.string.links_empty), color = c.text, fontSize = 16.sp, fontWeight = FontWeight(500))
                    Text(
                        stringResource(if (library.remember) R.string.links_empty_body else R.string.links_off),
                        color = c.textSecondary, fontSize = 14.sp, lineHeight = 20.sp,
                    )
                }
            } else {
                LinkGroup {
                    library.recents.forEachIndexed { i, r ->
                        if (i > 0) Separator()
                        RecentRow(r, now, library.isFavorite(r.url), actions, onCopy = { copy(context, r.url) })
                    }
                }
            }
        }
    }

    // A favourite removed while its dialog is open simply closes the dialog.
    renaming?.let { library.favoriteFor(it) }?.let { fav ->
        RenameDialog(fav, onDone = { name -> actions.onRename(fav.url, name); renaming = null }, onDismiss = { renaming = null })
    }
}

private fun copy(context: Context, url: String) {
    val clipboard = context.getSystemService(ClipboardManager::class.java) ?: return
    clipboard.setPrimaryClip(ClipData.newPlainText(context.getString(R.string.links_copied_label), url))
}

@Composable
private fun SectionHeader(title: String, trailing: @Composable () -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
        Caption(title, heading = true, modifier = Modifier.weight(1f))
        trailing()
    }
}

/** Rows in a card (Cinema, Signal) or between hairlines (Gallery). */
@Composable
private fun LinkGroup(content: @Composable () -> Unit) {
    val style = CastleThemeExt.style
    if (style.hairlines) {
        Column {
            Hairline()
            content()
            Hairline()
        }
    } else {
        CastleCard(color = if (style.dark) CastleThemeExt.colors.surface2 else CastleThemeExt.colors.surface, modifier = Modifier.fillMaxWidth()) {
            Column(Modifier.padding(horizontal = 4.dp)) { content() }
        }
    }
}

@Composable
private fun Separator() {
    Hairline(Modifier.padding(horizontal = if (CastleThemeExt.style.hairlines) 0.dp else 14.dp))
}

/** A row: the whole row opens the link; the trailing controls are separate targets. */
@Composable
private fun LinkRow(
    title: String,
    detail: String,
    description: String,
    onOpen: () -> Unit,
    stateText: String? = null,
    a11yActions: List<CustomAccessibilityAction> = emptyList(),
    trailing: @Composable () -> Unit,
) {
    val c = CastleThemeExt.colors
    val interaction = remember { MutableInteractionSource() }
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier.fillMaxWidth().heightIn(min = 64.dp),
    ) {
        Column(
            Modifier
                .weight(1f)
                .heightIn(min = 64.dp)
                .clickable(interactionSource = interaction, indication = LocalIndication.current, role = Role.Button, onClick = onOpen)
                .semantics(mergeDescendants = true) {
                    contentDescription = description
                    if (stateText != null) stateDescription = stateText
                    if (a11yActions.isNotEmpty()) customActions = a11yActions
                }
                .padding(start = 12.dp, end = 4.dp, top = 10.dp, bottom = 10.dp),
            verticalArrangement = Arrangement.spacedBy(2.dp, Alignment.CenterVertically),
        ) {
            Text(title, color = c.text, fontSize = 16.sp, fontWeight = FontWeight(500), maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(detail, color = c.textMuted, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        trailing()
    }
}

@Composable
private fun RecentRow(r: RecentLink, now: Long, favorite: Boolean, actions: LinkActions, onCopy: () -> Unit) {
    val site = LinkNormalizer.host(r.url)
    val time = relativeTime(now, r.lastVisitedAt).resolve()
    val visits = if (r.visits > 1) pluralStringResource(R.plurals.links_visits, r.visits, r.visits) else null
    val detail = listOfNotNull(site, time, visits).joinToString(" · ")
    LinkRow(
        title = r.title,
        detail = detail,
        description = listOf(r.title, site, time).plus(listOfNotNull(visits)).joinToString(", "),
        onOpen = { actions.onOpen(r.url) },
        stateText = if (favorite) stringResource(R.string.links_favorite_state) else null,
    ) {
        RowMenu(
            r.title,
            listOf(
                CastleMenuItem(stringResource(if (favorite) R.string.links_unfavorite else R.string.links_favorite), { actions.onToggleFavorite(r.url) }),
                CastleMenuItem(stringResource(R.string.links_copy), onCopy),
                CastleMenuItem(stringResource(R.string.links_remove), { actions.onRemoveRecent(r.url) }, danger = true),
            ),
        )
    }
}

@Composable
private fun FavoriteRow(
    f: FavoriteLink,
    index: Int,
    count: Int,
    editing: Boolean,
    actions: LinkActions,
    onRename: () -> Unit,
    onCopy: () -> Unit,
) {
    val site = LinkNormalizer.host(f.url)
    val upLabel = stringResource(R.string.links_move_up_cd, f.title)
    val downLabel = stringResource(R.string.links_move_down_cd, f.title)
    val moveUp = stringResource(R.string.links_move_up)
    val moveDown = stringResource(R.string.links_move_down)
    // TalkBack can reorder from the row itself, in or out of Edit.
    val custom = buildList {
        if (index > 0) add(CustomAccessibilityAction(moveUp) { actions.onMove(f.url, index - 1); true })
        if (index < count - 1) add(CustomAccessibilityAction(moveDown) { actions.onMove(f.url, index + 1); true })
    }
    LinkRow(
        title = f.title,
        detail = site,
        description = "${f.title}, $site",
        onOpen = { actions.onOpen(f.url) },
        a11yActions = custom,
    ) {
        if (editing) {
            CastleIconButton(
                painterResource(R.drawable.ic_arrow_up), upLabel, { actions.onMove(f.url, index - 1) },
                enabled = index > 0, size = 40.dp, iconSize = 18.dp,
            )
            CastleIconButton(
                painterResource(R.drawable.ic_arrow_down), downLabel, { actions.onMove(f.url, index + 1) },
                enabled = index < count - 1, size = 40.dp, iconSize = 18.dp,
            )
        } else {
            RowMenu(
                f.title,
                listOf(
                    CastleMenuItem(stringResource(R.string.links_unfavorite), { actions.onToggleFavorite(f.url) }),
                    CastleMenuItem(stringResource(R.string.links_rename), onRename),
                    CastleMenuItem(stringResource(R.string.links_copy), onCopy),
                ),
            )
        }
    }
}

/** The row's "more" control and its menu. */
@Composable
private fun RowMenu(title: String, items: List<CastleMenuItem>) {
    val c = CastleThemeExt.colors
    var open by remember { mutableStateOf(false) }
    val label = stringResource(R.string.links_menu, title)
    Box {
        CastleIconButton(
            painterResource(R.drawable.ic_more), label, { open = true },
            size = 40.dp, iconSize = 18.dp, fill = Color.Transparent, tint = c.textSecondary,
        )
        CastleMenu(expanded = open, onDismiss = { open = false }, items = items, title = label)
    }
}

@Composable
private fun RenameDialog(f: FavoriteLink, onDone: (String) -> Unit, onDismiss: () -> Unit) {
    val c = CastleThemeExt.colors
    var name by rememberSaveable(f.url) { mutableStateOf(f.title) }
    CastleDialog(
        title = stringResource(R.string.links_rename_title),
        onDismiss = onDismiss,
        actions = {
            CastleButton(stringResource(R.string.cancel), onDismiss, kind = ButtonKind.GHOST, height = 44.dp)
            CastleButton(stringResource(R.string.settings_save), { onDone(name) }, height = 44.dp)
        },
    ) {
        CastleTextField(
            value = name,
            onValueChange = { name = it.take(LinkLibrary.MAX_NAME) },
            label = stringResource(R.string.links_rename_field),
            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
            keyboardActions = KeyboardActions(onDone = { onDone(name) }),
            modifier = Modifier.fillMaxWidth(),
        )
        Text(stringResource(R.string.links_rename_hint, f.pageTitle), color = c.textMuted, fontSize = 13.sp, lineHeight = 18.sp)
    }
}

/** Save / Saved for the version chooser and the protected-site message (ADR 0014). */
@Composable
fun SaveLinkButton(saved: Boolean, onToggle: () -> Unit) {
    CastleButton(
        stringResource(if (saved) R.string.links_saved else R.string.links_save),
        onToggle,
        kind = ButtonKind.SECONDARY,
        icon = painterResource(if (saved) R.drawable.ic_star_fill else R.drawable.ic_star),
        contentDescription = stringResource(if (saved) R.string.links_unsave_cd else R.string.links_save_cd),
    )
}
