package com.aidenlive.castle.ui.common

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.aidenlive.castle.R
import com.aidenlive.castle.core.receiver.ReceiverKind
import com.aidenlive.castle.ui.theme.CastleRadius
import com.aidenlive.castle.ui.theme.CastleSpace
import com.aidenlive.castle.ui.theme.CastleThemeExt

/** Small-caps section label, announced as a heading. */
@Composable
fun SectionLabel(text: String, modifier: Modifier = Modifier) {
    Text(
        text = text.uppercase(),
        style = MaterialTheme.typography.labelSmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = modifier
            .padding(horizontal = CastleSpace.s5, vertical = CastleSpace.s3)
            .semantics { heading() },
    )
}

/** A notice band: tinted surface, a title, a sentence, and actions. Used for every state message. */
@Composable
fun Notice(
    title: String,
    body: String?,
    tone: NoticeTone = NoticeTone.INFO,
    modifier: Modifier = Modifier,
    actions: @Composable () -> Unit = {},
) {
    val c = CastleThemeExt.colors
    val (bg, fg) = when (tone) {
        NoticeTone.INFO -> c.infoSurface to c.info
        NoticeTone.WARNING -> c.warningSurface to c.warning
        NoticeTone.ERROR -> c.errorSurface to c.error
        NoticeTone.NEUTRAL -> c.surface3 to c.onSurface2
    }
    Surface(color = bg, shape = MaterialTheme.shapes.medium, modifier = modifier.fillMaxWidth()) {
        Column(Modifier.padding(CastleSpace.s4), verticalArrangement = Arrangement.spacedBy(CastleSpace.s2)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(8.dp).clip(MaterialTheme.shapes.extraSmall).background(fg))
                Text(title, style = MaterialTheme.typography.titleSmall, color = MaterialTheme.colorScheme.onSurface, modifier = Modifier.padding(start = CastleSpace.s2))
            }
            if (body != null) Text(body, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Row(horizontalArrangement = Arrangement.spacedBy(CastleSpace.s2)) { actions() }
        }
    }
}

enum class NoticeTone { INFO, WARNING, ERROR, NEUTRAL }

/** Receiver-category tile: the kind's glyph on its category tint (tokens catRoku, catCast…). */
@Composable
fun KindTile(kind: ReceiverKind, modifier: Modifier = Modifier) {
    val c = CastleThemeExt.colors
    val (bg, fg) = when (kind) {
        ReceiverKind.ROKU -> c.catRokuSurface to c.catRoku
        ReceiverKind.CHROMECAST -> c.catCastSurface to c.catCast
        ReceiverKind.APPLE_TV -> c.catAirplaySurface to c.catAirplay
        ReceiverKind.TV -> c.catDlnaSurface to c.catDlna
        ReceiverKind.OTHER -> c.surface3 to c.onSurface2
    }
    Box(
        modifier
            .size(44.dp)
            .clip(androidx.compose.foundation.shape.RoundedCornerShape(CastleRadius.sm))
            .background(bg),
        contentAlignment = Alignment.Center,
    ) {
        Icon(painterResource(kindIcon(kind)), contentDescription = null, tint = fg, modifier = Modifier.size(24.dp))
    }
}

@DrawableRes
fun kindIcon(kind: ReceiverKind): Int = when (kind) {
    ReceiverKind.CHROMECAST -> R.drawable.ic_cast
    else -> R.drawable.ic_tv
}

fun kindLabel(kind: ReceiverKind): Int = when (kind) {
    ReceiverKind.ROKU -> R.string.kind_roku
    ReceiverKind.CHROMECAST -> R.string.kind_chromecast
    ReceiverKind.APPLE_TV -> R.string.kind_apple_tv
    ReceiverKind.TV -> R.string.kind_tv
    ReceiverKind.OTHER -> R.string.kind_other
}

@Composable
fun Pill(text: String, background: Color, content: Color, modifier: Modifier = Modifier) {
    Surface(color = background, contentColor = content, shape = MaterialTheme.shapes.extraLarge, modifier = modifier) {
        Text(text, style = MaterialTheme.typography.labelMedium, modifier = Modifier.padding(horizontal = CastleSpace.s3, vertical = CastleSpace.s1))
    }
}
