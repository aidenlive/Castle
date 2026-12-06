package com.aidenlive.castle.ui.findvideo

import android.webkit.WebView
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.aidenlive.castle.R
import com.aidenlive.castle.core.media.UrlResolver
import com.aidenlive.castle.ui.common.resolve
import com.aidenlive.castle.ui.components.ButtonKind
import com.aidenlive.castle.ui.components.Caption
import com.aidenlive.castle.ui.components.CastleButton
import com.aidenlive.castle.ui.components.CastleIconButton
import com.aidenlive.castle.ui.components.CastleNotice
import com.aidenlive.castle.ui.components.Hairline
import com.aidenlive.castle.ui.components.NoticeTone
import com.aidenlive.castle.ui.components.NumberCell
import com.aidenlive.castle.ui.components.ScreenTopBar
import com.aidenlive.castle.ui.components.StateArt
import com.aidenlive.castle.ui.components.StateIllustration
import com.aidenlive.castle.ui.components.rememberHaptics
import com.aidenlive.castle.ui.theme.CastleThemeExt

/** Find video: the page on top, the streams it plays below (ADR 0011 step 3). */
@Composable
fun FindVideoRoute(vm: FindVideoViewModel, onClose: () -> Unit, onStarted: () -> Unit, modifier: Modifier = Modifier) {
    val state by vm.state.collectAsStateWithLifecycle()
    val library by vm.library.collectAsStateWithLifecycle()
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
        saved = library.isFavorite(state.pageUrl),
        onToggleSaved = vm::toggleFavorite,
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

/** Find video's chrome: Castle's top bar over the page, the streams it plays in a panel below. */
@Composable
fun FindVideoScreen(
    state: FindVideoUi,
    onClose: () -> Unit,
    onCast: (String) -> Unit,
    onReplace: () -> Unit,
    onKeep: () -> Unit,
    onDismissMessage: () -> Unit,
    modifier: Modifier = Modifier,
    /** The page is a favourite (ADR 0014): the star is filled. */
    saved: Boolean = false,
    /** The star; null hides it. */
    onToggleSaved: (() -> Unit)? = null,
    page: @Composable (Modifier) -> Unit,
) {
    val c = CastleThemeExt.colors
    val haptics = rememberHaptics()
    Column(modifier.fillMaxSize().background(c.background).windowInsetsPadding(WindowInsets.safeDrawing)) {
        ScreenTopBar(
            title = stringResource(R.string.find_title),
            subtitle = state.pageTitle ?: state.pageUrl,
            onBack = onClose,
            backLabel = stringResource(R.string.close),
            trailing = {
                if (onToggleSaved != null) {
                    CastleIconButton(
                        painterResource(if (saved) R.drawable.ic_star_fill else R.drawable.ic_star),
                        stringResource(if (saved) R.string.links_unsave_cd else R.string.links_save_cd),
                        {
                            haptics.confirm()
                            onToggleSaved()
                        },
                        tint = if (saved) c.primary else null,
                    )
                }
            },
        )
        page(Modifier.weight(1f).fillMaxWidth())
        StreamsPanel(state, onCast, onReplace, onKeep, onDismissMessage)
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun StreamsPanel(state: FindVideoUi, onCast: (String) -> Unit, onReplace: () -> Unit, onKeep: () -> Unit, onDismissMessage: () -> Unit) {
    val c = CastleThemeExt.colors
    val style = CastleThemeExt.style
    val shape = RoundedCornerShape(topStart = style.heroRadius, topEnd = style.heroRadius)
    Column(
        Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(c.surface)
            .then(if (style.hairlines) Modifier.border(1.dp, c.outlineSoft, shape) else Modifier)
            .heightIn(max = 340.dp)
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 20.dp, vertical = 18.dp)
            .semantics { liveRegion = LiveRegionMode.Polite },
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        state.message?.let { msg ->
            CastleNotice(msg.resolve(), null, NoticeTone.ERROR) {
                CastleButton(stringResource(R.string.ok), onDismissMessage, kind = ButtonKind.SECONDARY, height = 40.dp)
            }
        }
        if (state.busy) {
            CastleNotice(stringResource(R.string.busy_title, state.receiverName), stringResource(R.string.busy_body), NoticeTone.WARNING) {
                CastleButton(stringResource(R.string.busy_replace), onReplace, height = 40.dp)
                CastleButton(stringResource(R.string.busy_keep), onKeep, kind = ButtonKind.SECONDARY, height = 40.dp)
            }
        }
        when {
            state.pageProtected -> CastleNotice(UrlResolver.PROTECTED_MESSAGE, stringResource(R.string.find_protected_body), NoticeTone.WARNING)
            state.streams.isEmpty() -> Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                StateIllustration(StateArt.SEARCHING, size = 72.dp)
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(stringResource(R.string.find_empty_title), color = c.text, fontSize = 18.sp, fontWeight = FontWeight(500))
                    Text(stringResource(R.string.find_empty_body, state.receiverName), color = c.textSecondary, fontSize = 14.sp, lineHeight = 20.sp)
                }
            }
            else -> {
                Caption(pluralStringResource(R.plurals.find_found, state.streams.size, state.streams.size, state.receiverName), heading = true)
                state.streams.forEachIndexed { i, s ->
                    StreamRowView(i, s, sending = state.sending, onCast = onCast)
                    if (style.hairlines) Hairline()
                }
            }
        }
    }
}

@Composable
private fun StreamRowView(index: Int, row: StreamRow, sending: String?, onCast: (String) -> Unit) {
    val c = CastleThemeExt.colors
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        modifier = Modifier.fillMaxWidth().heightIn(min = 56.dp),
    ) {
        NumberCell(index + 1)
        Column(Modifier.weight(1f)) {
            Text(row.label.resolve(), color = c.text, fontSize = 16.sp, fontWeight = FontWeight(500))
            Text(row.detail, color = c.textMuted, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        CastleButton(
            stringResource(R.string.find_cast), { onCast(row.url) },
            enabled = sending == null || sending == row.url,
            loading = sending == row.url,
            height = 44.dp,
        )
    }
}
