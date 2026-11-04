package com.aidenlive.castle.ui.components

import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.aidenlive.castle.R
import com.aidenlive.castle.core.receiver.Protocol
import com.aidenlive.castle.core.receiver.ReceiverKind
import com.aidenlive.castle.ui.theme.CastleColorScheme
import com.aidenlive.castle.ui.theme.CastleThemeExt
import java.util.Locale

/** A card in the look's shape: surface fill and a faint border (Cinema, Signal) or a hairline frame (Gallery). */
@Composable
fun CastleCard(
    modifier: Modifier = Modifier,
    onClick: (() -> Unit)? = null,
    shape: Shape = RoundedCornerShape(CastleThemeExt.style.cardRadius),
    color: Color = CastleThemeExt.colors.surface,
    border: Color? = cardBorder(CastleThemeExt.colors, CastleThemeExt.style.dark),
    onClickLabel: String? = null,
    content: @Composable BoxScope.() -> Unit,
) {
    val interaction = remember { MutableInteractionSource() }
    Box(
        modifier = modifier
            .then(if (onClick != null) Modifier.pressScale(interaction) else Modifier)
            .clip(shape)
            .background(color)
            .then(if (border != null) Modifier.border(1.dp, border, shape) else Modifier)
            .then(
                if (onClick != null) {
                    Modifier.clickable(
                        interactionSource = interaction,
                        indication = LocalIndication.current,
                        onClickLabel = onClickLabel,
                        role = Role.Button,
                        onClick = onClick,
                    )
                } else {
                    Modifier
                },
            ),
        content = content,
    )
}

/** Card border: white at 7 % on dark grounds (as in the references), the soft outline on light. */
fun cardBorder(c: CastleColorScheme, dark: Boolean): Color = if (dark) c.text.copy(alpha = 0.07f) else c.outlineSoft

enum class NoticeTone { INFO, SUCCESS, WARNING, ERROR, NEUTRAL }

private data class ToneColors(val dot: Color, val fill: Color)

private fun toneColors(tone: NoticeTone, c: CastleColorScheme): ToneColors = when (tone) {
    NoticeTone.INFO -> ToneColors(c.primary, c.surface)
    NoticeTone.SUCCESS -> ToneColors(c.success, c.successSurface)
    NoticeTone.WARNING -> ToneColors(c.warning, c.warningSurface)
    NoticeTone.ERROR -> ToneColors(c.error, c.errorSurface)
    NoticeTone.NEUTRAL -> ToneColors(c.textMuted, c.surface)
}

/**
 * Every state message: a title, a sentence and actions, in the look's shape. Gallery draws it
 * between hairlines with a tone bar; the others as a tinted card with a tone dot.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun CastleNotice(
    title: String,
    body: String?,
    tone: NoticeTone = NoticeTone.INFO,
    modifier: Modifier = Modifier,
    actions: (@Composable () -> Unit)? = null,
) {
    val c = CastleThemeExt.colors
    val style = CastleThemeExt.style
    val t = toneColors(tone, c)
    val inner: @Composable () -> Unit = {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                if (!style.hairlines) StatusDot(t.dot)
                Text(title, color = c.text, fontSize = 16.sp, fontWeight = FontWeight(500), modifier = Modifier.weight(1f, fill = false))
            }
            if (body != null) Text(body, color = c.textSecondary, fontSize = 14.sp, lineHeight = 20.sp)
            if (actions != null) {
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier.padding(top = 6.dp),
                ) { actions() }
            }
        }
    }
    if (style.hairlines) {
        Row(
            modifier
                .fillMaxWidth()
                .semantics(mergeDescendants = false) { liveRegion = LiveRegionMode.Polite }
                .padding(vertical = 14.dp),
        ) {
            Box(Modifier.width(2.dp).heightIn(min = 40.dp).background(t.dot))
            Box(Modifier.padding(start = 14.dp)) { inner() }
        }
    } else {
        Box(
            modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(style.cardRadius))
                .background(t.fill)
                .border(1.dp, cardBorder(c, style.dark), RoundedCornerShape(style.cardRadius))
                .semantics { liveRegion = LiveRegionMode.Polite }
                .padding(18.dp),
        ) { inner() }
    }
}

/** A small round status light. */
@Composable
fun StatusDot(color: Color, modifier: Modifier = Modifier, size: Dp = 8.dp) {
    Box(modifier.size(size).clip(CircleShape).background(color))
}

/** The receiver categories, each a colour family by meaning (ADR 0012). */
enum class Category { ROKU, CAST, AIRPLAY, DLNA, OTHER }

fun ReceiverKind.category(): Category = when (this) {
    ReceiverKind.ROKU -> Category.ROKU
    ReceiverKind.CHROMECAST -> Category.CAST
    ReceiverKind.APPLE_TV -> Category.AIRPLAY
    ReceiverKind.TV -> Category.DLNA
    ReceiverKind.OTHER -> Category.OTHER
}

fun Protocol.category(): Category = when (this) {
    Protocol.CRP, Protocol.ECP -> Category.ROKU
    Protocol.CAST -> Category.CAST
    Protocol.AIRPLAY -> Category.AIRPLAY
    Protocol.DLNA -> Category.DLNA
}

data class CategoryColors(val content: Color, val surface: Color)

fun Category.colors(c: CastleColorScheme): CategoryColors = when (this) {
    Category.ROKU -> CategoryColors(c.catRoku, c.catRokuSurface)
    Category.CAST -> CategoryColors(c.catCast, c.catCastSurface)
    Category.AIRPLAY -> CategoryColors(c.catAirplay, c.catAirplaySurface)
    Category.DLNA -> CategoryColors(c.catDlna, c.catDlnaSurface)
    Category.OTHER -> CategoryColors(c.textSecondary, c.surface2)
}

fun Category.label(): Int = when (this) {
    Category.ROKU -> R.string.cat_roku
    Category.CAST -> R.string.cat_cast
    Category.AIRPLAY -> R.string.cat_airplay
    Category.DLNA -> R.string.cat_dlna
    Category.OTHER -> R.string.cat_other
}

/** "Roku", "Cast", "AirPlay", "DLNA" on the category's tint. */
@Composable
fun CategoryBadge(category: Category, modifier: Modifier = Modifier) {
    val cc = category.colors(CastleThemeExt.colors)
    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .heightIn(min = 24.dp)
            .clip(RoundedCornerShape(CastleThemeExt.style.badgeRadius))
            .background(cc.surface)
            .padding(horizontal = 8.dp, vertical = 3.dp),
    ) {
        Text(stringResource(category.label()), color = cc.content, fontSize = 13.sp, fontWeight = FontWeight(500), maxLines = 1)
    }
}

/** Small mono capitals, announced as a heading when [heading] is set. */
@Composable
fun Caption(text: String, modifier: Modifier = Modifier, color: Color = CastleThemeExt.colors.textMuted, heading: Boolean = false) {
    Text(
        text = text.uppercase(Locale.getDefault()),
        style = CastleThemeExt.style.caption,
        color = color,
        modifier = if (heading) modifier.semantics { heading() } else modifier,
    )
}

/** A full-width 1 dp rule in the soft outline colour. */
@Composable
fun Hairline(modifier: Modifier = Modifier, color: Color = CastleThemeExt.colors.outlineSoft) {
    Box(modifier.fillMaxWidth().height(1.dp).background(color))
}

/** Gallery's framed mono number ("01"). */
@Composable
fun NumberCell(number: Int, modifier: Modifier = Modifier, selected: Boolean = false) {
    val c = CastleThemeExt.colors
    val shape = RoundedCornerShape(CastleThemeExt.style.badgeRadius)
    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .size(28.dp)
            .clip(shape)
            .background(if (selected) c.primary else Color.Transparent)
            .border(1.dp, if (selected) c.primary else c.outlineSoft, shape),
    ) {
        Text(
            String.format(Locale.ROOT, "%02d", number),
            style = CastleThemeExt.style.caption.copy(fontSize = 12.sp, letterSpacing = 0.sp),
            color = if (selected) c.onPrimary else c.textMuted,
        )
    }
}

/**
 * A single-choice chip (photo time, repeat mode): 40 dp tall inside a 48 dp target; the
 * selected one takes the primary fill. TalkBack reads "<label>, selected".
 */
@Composable
fun CastleChip(text: String, selected: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val c = CastleThemeExt.colors
    val colors = buttonColors(if (selected) ButtonKind.PRIMARY else ButtonKind.SECONDARY, c, CastleThemeExt.style.controls, enabled = true)
    val interaction = remember { MutableInteractionSource() }
    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .heightIn(min = 48.dp)
            .selectable(selected = selected, interactionSource = interaction, indication = null, role = Role.RadioButton, onClick = onClick),
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .pressScale(interaction)
                .heightIn(min = 40.dp)
                .widthIn(min = 48.dp)
                .clip(CircleShape)
                .background(colors.fill)
                .then(if (colors.border != null) Modifier.border(1.dp, colors.border, CircleShape) else Modifier)
                .padding(horizontal = 16.dp, vertical = 8.dp),
        ) {
            Text(text, color = colors.content, fontSize = 14.sp, fontWeight = FontWeight(500))
        }
    }
}

/** A spinner and a sentence, read politely by TalkBack. */
@Composable
fun LoadingLine(text: String, modifier: Modifier = Modifier) {
    val c = CastleThemeExt.colors
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        modifier = modifier.semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
    ) {
        CircularProgressIndicator(modifier = Modifier.size(20.dp), color = c.primary, strokeWidth = 2.dp, trackColor = c.text.copy(alpha = 0.1f))
        Text(text, color = c.textSecondary, fontSize = 16.sp)
    }
}

/** The numbered list of likely causes in an empty state (spec F1): "01 Your phone and TV…". */
@Composable
fun CauseList(causes: List<String>, modifier: Modifier = Modifier) {
    val c = CastleThemeExt.colors
    Column(modifier, verticalArrangement = Arrangement.spacedBy(12.dp)) {
        causes.forEachIndexed { i, text ->
            Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                NumberCell(i + 1)
                Text(text, color = c.textSecondary, fontSize = 15.sp, lineHeight = 21.sp, modifier = Modifier.padding(top = 3.dp))
            }
        }
    }
}

/** The title block of every sheet: look-styled title, optional sentence. */
@Composable
fun SheetTitle(title: String, modifier: Modifier = Modifier, subtitle: String? = null) {
    val c = CastleThemeExt.colors
    Column(modifier, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(
            title, style = CastleThemeExt.style.sheetTitle, color = c.text,
            maxLines = 3, overflow = TextOverflow.Ellipsis,
            modifier = Modifier.semantics { heading() },
        )
        if (subtitle != null) Text(subtitle, color = c.textSecondary, fontSize = 15.sp, lineHeight = 22.sp)
    }
}
