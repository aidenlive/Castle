package com.aidenlive.castle.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.error
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.aidenlive.castle.R
import com.aidenlive.castle.ui.theme.CastleThemeExt

/**
 * Every bottom sheet: the look's surface and radius, a slim handle, the overlay scrim, and
 * padding for the content. [content] is laid out in a column with 16 dp gaps.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CastleSheet(onDismissRequest: () -> Unit, content: @Composable ColumnScope.() -> Unit) {
    val c = CastleThemeExt.colors
    val style = CastleThemeExt.style
    val radius = style.heroRadius + 4.dp
    ModalBottomSheet(
        onDismissRequest = onDismissRequest,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        shape = RoundedCornerShape(topStart = radius, topEnd = radius),
        containerColor = if (style.dark) c.surface else c.background,
        contentColor = c.text,
        tonalElevation = 0.dp,
        scrimColor = c.overlay,
        dragHandle = {
            Box(
                Modifier
                    .padding(top = 12.dp, bottom = 8.dp)
                    .size(width = 40.dp, height = 4.dp)
                    .clip(CircleShape)
                    .background(c.text.copy(alpha = 0.24f)),
            )
        },
    ) {
        Column(
            Modifier
                .fillMaxWidth()
                .padding(horizontal = 24.dp)
                .padding(top = 8.dp, bottom = 32.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
            content = content,
        )
    }
}

/** Snackbars as an inverse pill (Cinema, Signal) or a framed bar (Gallery), above the navigation bar. */
@Composable
fun CastleSnackbarHost(state: SnackbarHostState, modifier: Modifier = Modifier) {
    val c = CastleThemeExt.colors
    val style = CastleThemeExt.style
    SnackbarHost(state, modifier) { data ->
        val shape = RoundedCornerShape(if (style.hairlines) style.tileRadius else 22.dp)
        Box(
            Modifier
                .fillMaxWidth()
                .clip(shape)
                .background(c.inverseSurface)
                .semantics { liveRegion = LiveRegionMode.Polite }
                .padding(horizontal = 20.dp, vertical = 16.dp),
        ) {
            Text(data.visuals.message, color = c.inverseText, fontSize = 15.sp, lineHeight = 21.sp)
        }
    }
}

/**
 * The bar at the top of secondary screens (Settings, Find video): a round back control and a
 * title, with optional trailing content. No Material top app bar.
 */
@Composable
fun ScreenTopBar(
    title: String,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
    backLabel: String = stringResource(R.string.back),
    trailing: (@Composable () -> Unit)? = null,
) {
    val c = CastleThemeExt.colors
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        modifier = modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp),
    ) {
        CastleIconButton(painterResource(R.drawable.ic_back), backLabel, onBack)
        Column(Modifier.weight(1f)) {
            Text(
                title, color = c.text, fontSize = 18.sp, fontWeight = FontWeight(500), maxLines = 2,
                overflow = TextOverflow.Ellipsis, modifier = Modifier.semantics { heading() },
            )
            if (subtitle != null) {
                Text(subtitle, color = c.textMuted, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        trailing?.invoke()
    }
}

/**
 * A text field in the look: label above, a 52 dp field with a primary focus ring, an error
 * line below that TalkBack announces.
 */
@Composable
fun CastleTextField(
    value: String,
    onValueChange: (String) -> Unit,
    label: String,
    modifier: Modifier = Modifier,
    placeholder: String? = null,
    error: String? = null,
    enabled: Boolean = true,
    keyboardOptions: KeyboardOptions = KeyboardOptions.Default,
    keyboardActions: KeyboardActions = KeyboardActions.Default,
) {
    val c = CastleThemeExt.colors
    val style = CastleThemeExt.style
    var focused by remember { mutableStateOf(false) }
    val errorMessage: String? = error
    val shape = RoundedCornerShape(if (style.hairlines) style.tileRadius else 16.dp)
    val ring = when {
        error != null -> c.error
        focused -> c.primary
        else -> if (style.dark) c.text.copy(alpha = 0.12f) else c.border
    }
    Column(modifier, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(label, color = c.textSecondary, fontSize = 14.sp, fontWeight = FontWeight(500))
        BasicTextField(
            value = value,
            onValueChange = onValueChange,
            enabled = enabled,
            singleLine = true,
            textStyle = TextStyle(color = c.text, fontSize = 17.sp),
            cursorBrush = SolidColor(c.primary),
            keyboardOptions = keyboardOptions,
            keyboardActions = keyboardActions,
            modifier = Modifier
                .fillMaxWidth()
                .onFocusChanged { focused = it.isFocused }
                .semantics {
                    contentDescription = label
                    if (errorMessage != null) this.error(errorMessage)
                },
            decorationBox = { inner ->
                Box(
                    contentAlignment = Alignment.CenterStart,
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = 52.dp)
                        .clip(shape)
                        .background(if (style.dark) c.surface2 else c.surface)
                        .border(if (focused || error != null) 2.dp else 1.dp, ring, shape)
                        .padding(horizontal = 16.dp, vertical = 12.dp),
                ) {
                    if (value.isEmpty() && placeholder != null) Text(placeholder, color = c.textMuted, fontSize = 17.sp)
                    inner()
                }
            },
        )
        if (error != null) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                StatusDot(c.error)
                Text(
                    error, color = c.errorText, fontSize = 14.sp,
                    modifier = Modifier.padding(start = 8.dp).weight(1f).semantics { liveRegion = LiveRegionMode.Assertive },
                )
            }
        }
    }
}
