package com.aidenlive.castle.ui.components

import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupProperties
import com.aidenlive.castle.ui.theme.CastleThemeExt

/** One action in a [CastleMenu]. [danger] draws it in the error text colour (Remove). */
data class CastleMenuItem(val text: String, val onClick: () -> Unit, val danger: Boolean = false)

/**
 * A small menu in the look (row menus: Favourite, Rename, Copy link, Remove). Place it in a
 * Box with its anchor; it opens below the anchor's end edge. Back or a tap outside closes it.
 * Every item is at least 48 dp tall. No Material menu: the look's surface, border and radius.
 */
@Composable
fun CastleMenu(expanded: Boolean, onDismiss: () -> Unit, items: List<CastleMenuItem>, title: String? = null) {
    if (!expanded) return
    val c = CastleThemeExt.colors
    val style = CastleThemeExt.style
    val shape = RoundedCornerShape(if (style.hairlines) style.tileRadius else 18.dp)
    val offset = with(LocalDensity.current) { IntOffset(0, 48.dp.roundToPx()) }
    Popup(
        alignment = Alignment.TopEnd,
        offset = offset,
        onDismissRequest = onDismiss,
        properties = PopupProperties(focusable = true),
    ) {
        Column(
            Modifier
                .widthIn(min = 200.dp, max = 300.dp)
                .clip(shape)
                .background(if (style.dark) c.surface2 else c.surface)
                .border(1.dp, if (style.dark) c.text.copy(alpha = 0.1f) else c.borderStrong, shape)
                .then(if (title != null) Modifier.semantics { paneTitle = title } else Modifier)
                .padding(vertical = 6.dp),
        ) {
            for (item in items) {
                val interaction = remember { MutableInteractionSource() }
                Box(
                    contentAlignment = Alignment.CenterStart,
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = 48.dp)
                        .clickable(
                            interactionSource = interaction,
                            indication = LocalIndication.current,
                            role = Role.Button,
                        ) {
                            onDismiss()
                            item.onClick()
                        }
                        .padding(horizontal = 18.dp, vertical = 10.dp),
                ) {
                    Text(item.text, color = if (item.danger) c.errorText else c.text, fontSize = 16.sp)
                }
            }
        }
    }
}

/**
 * A dialog in the look: title, content, then actions (primary last). Used for Rename and
 * for confirmations (Clear recent links). No Material dialog.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun CastleDialog(
    title: String,
    onDismiss: () -> Unit,
    actions: @Composable () -> Unit,
    content: @Composable ColumnScope.() -> Unit = {},
) {
    val c = CastleThemeExt.colors
    val style = CastleThemeExt.style
    val shape = RoundedCornerShape(style.heroRadius)
    Dialog(onDismissRequest = onDismiss) {
        Column(
            Modifier
                .fillMaxWidth()
                .clip(shape)
                .background(if (style.dark) c.surface else c.background)
                .border(1.dp, cardBorder(c, style.dark), shape)
                .semantics { paneTitle = title }
                .padding(24.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            Text(
                title, style = style.sheetTitle.copy(fontSize = 22.sp, lineHeight = 26.sp), color = c.text,
                modifier = Modifier.semantics { heading() },
            )
            content()
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(10.dp, Alignment.End),
                verticalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier.fillMaxWidth(),
            ) { actions() }
        }
    }
}

/**
 * An on/off setting: the label (and an optional sentence) with a switch drawn in the look's
 * colours. The whole row is one 48 dp+ target; TalkBack reads it as a switch with its state.
 */
@Composable
fun CastleSwitch(
    label: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
    description: String? = null,
    enabled: Boolean = true,
) {
    val c = CastleThemeExt.colors
    val reduced = CastleThemeExt.reducedMotion
    val interaction = remember { MutableInteractionSource() }
    val thumb by animateDpAsState(
        targetValue = if (checked) 22.dp else 2.dp,
        animationSpec = if (reduced) snap() else spring(),
        label = "switchThumb",
    )
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(16.dp),
        modifier = modifier
            .fillMaxWidth()
            .heightIn(min = 56.dp)
            .toggleable(
                value = checked,
                interactionSource = interaction,
                indication = LocalIndication.current,
                enabled = enabled,
                role = Role.Switch,
                onValueChange = onCheckedChange,
            ),
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(label, color = if (enabled) c.text else c.textDisabled, fontSize = 16.sp, fontWeight = FontWeight(500))
            if (description != null) Text(description, color = c.textSecondary, fontSize = 14.sp, lineHeight = 20.sp)
        }
        Box(
            Modifier
                .pressScale(interaction, enabled)
                .size(width = 48.dp, height = 28.dp)
                .clip(CircleShape)
                .background(if (checked) c.primary else c.surface3)
                .then(if (checked) Modifier else Modifier.border(1.dp, c.borderStrong, CircleShape)),
        ) {
            Box(
                Modifier
                    .offset(x = thumb, y = 2.dp)
                    .size(24.dp)
                    .clip(CircleShape)
                    .background(if (checked) c.onPrimary else c.textSecondary),
            )
        }
    }
}

