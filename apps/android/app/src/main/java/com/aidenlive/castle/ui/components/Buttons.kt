package com.aidenlive.castle.ui.components

import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.painter.Painter
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.aidenlive.castle.ui.theme.CastleColorScheme
import com.aidenlive.castle.ui.theme.CastleThemeExt
import com.aidenlive.castle.ui.theme.ControlStyle

/** What a button is for; colours come from the active look's tokens. */
enum class ButtonKind {
    /** The one main action: primary fill. */
    PRIMARY,

    /** Other actions: glass (Cinema), outline (Signal) or white with a border (Gallery). */
    SECONDARY,

    /** Words only (Gallery's transport, Cancel). */
    GHOST,

    /** On an inverse surface (Signal's bottom card): the page colour as fill. */
    ON_INVERSE,

    /** Destructive (Stop, Forget): error text on the secondary treatment. */
    DANGER,
}

internal data class ButtonColors(val fill: Color, val content: Color, val border: Color?)

internal fun buttonColors(kind: ButtonKind, c: CastleColorScheme, controls: ControlStyle, enabled: Boolean): ButtonColors {
    if (!enabled) {
        return when (kind) {
            ButtonKind.GHOST -> ButtonColors(Color.Transparent, c.textDisabled, null)
            else -> ButtonColors(c.surface2, c.textDisabled, null)
        }
    }
    val secondaryFill = when (controls) {
        ControlStyle.GLASS -> c.scrimStrong
        ControlStyle.OUTLINE -> Color.Transparent
        ControlStyle.FRAMED -> c.surface
    }
    val secondaryBorder = when (controls) {
        ControlStyle.GLASS -> null
        ControlStyle.OUTLINE -> c.text.copy(alpha = 0.2f)
        ControlStyle.FRAMED -> c.borderStrong
    }
    return when (kind) {
        ButtonKind.PRIMARY -> ButtonColors(c.primary, c.onPrimary, null)
        ButtonKind.SECONDARY -> ButtonColors(secondaryFill, c.text, secondaryBorder)
        ButtonKind.GHOST -> ButtonColors(Color.Transparent, c.text, null)
        ButtonKind.ON_INVERSE -> ButtonColors(c.inverseText, c.inverseSurface, null)
        ButtonKind.DANGER -> ButtonColors(secondaryFill, c.errorText, secondaryBorder)
    }
}

/**
 * Castle's button: 52 dp tall, fully rounded, scales down when pressed. Text wraps rather
 * than truncating at large font scales.
 */
@Composable
fun CastleButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    kind: ButtonKind = ButtonKind.PRIMARY,
    enabled: Boolean = true,
    icon: Painter? = null,
    loading: Boolean = false,
    height: Dp = 52.dp,
    contentDescription: String? = null,
) {
    val c = CastleThemeExt.colors
    val colors = buttonColors(kind, c, CastleThemeExt.style.controls, enabled)
    val interaction = remember { MutableInteractionSource() }
    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .then(if (height < 48.dp) Modifier.minimumInteractiveComponentSize() else Modifier)
            .pressScale(interaction, enabled && !loading)
            .defaultMinSize(minWidth = 48.dp)
            .heightIn(min = height)
            .clip(CircleShape)
            .background(colors.fill)
            .then(if (colors.border != null) Modifier.border(1.dp, colors.border, CircleShape) else Modifier)
            .clickable(
                interactionSource = interaction,
                indication = LocalIndication.current,
                enabled = enabled && !loading,
                role = Role.Button,
                onClick = onClick,
            )
            .then(if (contentDescription != null) Modifier.semantics { this.contentDescription = contentDescription } else Modifier)
            .padding(horizontal = if (kind == ButtonKind.GHOST) 12.dp else 22.dp, vertical = 8.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            if (loading) {
                CircularProgressIndicator(modifier = Modifier.size(18.dp), color = colors.content, strokeWidth = 2.dp)
            } else if (icon != null) {
                Icon(icon, contentDescription = null, tint = colors.content, modifier = Modifier.size(20.dp))
            }
            Text(text, color = colors.content, fontSize = 16.sp, fontWeight = FontWeight(500), textAlign = TextAlign.Center)
        }
    }
}

/**
 * A round icon control: [size] visual (44 dp by default) inside at least a 48 dp touch target.
 * [style] defaults to the look's control style; [filled] gives it a solid [fill] instead.
 */
@Composable
fun CastleIconButton(
    painter: Painter,
    contentDescription: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    size: Dp = 44.dp,
    iconSize: Dp = 20.dp,
    enabled: Boolean = true,
    style: ControlStyle = CastleThemeExt.style.controls,
    fill: Color? = null,
    tint: Color? = null,
) {
    val c = CastleThemeExt.colors
    val interaction = remember { MutableInteractionSource() }
    val bg = fill ?: when (style) {
        ControlStyle.GLASS -> c.scrim
        ControlStyle.OUTLINE -> Color.Transparent
        ControlStyle.FRAMED -> c.surface
    }
    val border = if (fill != null) null else when (style) {
        ControlStyle.GLASS -> null
        ControlStyle.OUTLINE -> c.text.copy(alpha = 0.16f)
        ControlStyle.FRAMED -> c.outlineSoft
    }
    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .minimumInteractiveComponentSize()
            .pressScale(interaction, enabled)
            .size(size)
            .clip(CircleShape)
            .background(bg)
            .then(if (border != null) Modifier.border(1.dp, border, CircleShape) else Modifier)
            .clickable(
                interactionSource = interaction,
                indication = LocalIndication.current,
                enabled = enabled,
                role = Role.Button,
                onClick = onClick,
            )
            .semantics { this.contentDescription = contentDescription },
    ) {
        Icon(painter, contentDescription = null, tint = tint ?: if (enabled) c.text else c.textDisabled, modifier = Modifier.size(iconSize))
    }
}

/**
 * Gallery's controls set as words ("Previous", "−10"): plain text with a 48 dp target.
 * [contentDescription] spells out terse labels for TalkBack.
 */
@Composable
fun WordButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    color: Color = CastleThemeExt.colors.text,
    fontSize: Int = 16,
    contentDescription: String? = null,
) {
    val c = CastleThemeExt.colors
    val interaction = remember { MutableInteractionSource() }
    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .pressScale(interaction, enabled)
            .heightIn(min = 48.dp)
            .widthIn(min = 48.dp)
            .clip(CircleShape)
            .clickable(
                interactionSource = interaction,
                indication = LocalIndication.current,
                enabled = enabled,
                role = Role.Button,
                onClick = onClick,
            )
            .then(if (contentDescription != null) Modifier.semantics { this.contentDescription = contentDescription } else Modifier)
            .padding(horizontal = 6.dp),
    ) {
        Text(text, color = if (enabled) color else c.textDisabled, fontSize = fontSize.sp, textAlign = TextAlign.Center)
    }
}

/**
 * A round control with any content (transport buttons, "−10"): [size] visual, at least a
 * 48 dp target, optional [fill] and [border], press scale and ripple.
 */
@Composable
fun CastleRoundButton(
    onClick: () -> Unit,
    contentDescription: String,
    modifier: Modifier = Modifier,
    size: Dp = 52.dp,
    fill: Color = Color.Transparent,
    border: Color? = null,
    enabled: Boolean = true,
    content: @Composable BoxScope.() -> Unit,
) {
    val interaction = remember { MutableInteractionSource() }
    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .minimumInteractiveComponentSize()
            .pressScale(interaction, enabled)
            .size(size)
            .clip(CircleShape)
            .background(fill)
            .then(if (border != null) Modifier.border(1.dp, border, CircleShape) else Modifier)
            .clickable(
                interactionSource = interaction,
                indication = LocalIndication.current,
                enabled = enabled,
                role = Role.Button,
                onClick = onClick,
            )
            .semantics { this.contentDescription = contentDescription },
        content = content,
    )
}
