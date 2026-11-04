package com.aidenlive.castle.ui.components

import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.aidenlive.castle.R
import com.aidenlive.castle.data.settings.Look
import com.aidenlive.castle.ui.theme.CastleThemeExt

/** What a designed state is about; picks its illustration. */
enum class StateArt { SEARCHING, NO_WIFI, PERMISSION, EMPTY, ERROR, NOTHING_PLAYING }

/**
 * The picture above a state: Signal's rings, Cinema's lit disc, Gallery's hairline frame,
 * each around the state's glyph. Searching animates (rings spread, a tick runs along the
 * frame) unless reduced motion is on. Decorative.
 */
@Composable
fun StateIllustration(art: StateArt, modifier: Modifier = Modifier, size: Dp = 168.dp) {
    val c = CastleThemeExt.colors
    val look = CastleThemeExt.look
    val reduced = CastleThemeExt.reducedMotion
    val animate = art == StateArt.SEARCHING && !reduced
    val transition = rememberInfiniteTransition(label = "state")
    val phase by transition.animateFloat(
        initialValue = 0f,
        targetValue = if (animate) 1f else 0f,
        animationSpec = infiniteRepeatable(tween(2400, easing = LinearEasing), RepeatMode.Restart),
        label = "phase",
    )
    val accent = when (art) {
        StateArt.ERROR -> c.error
        StateArt.NO_WIFI, StateArt.PERMISSION -> c.warning
        else -> c.primary
    }
    Box(modifier.size(size).clearAndSetSemantics { }, contentAlignment = Alignment.Center) {
        when (look) {
            Look.GALLERY -> {
                val frame = size * 0.62f
                Box(
                    Modifier
                        .size(frame)
                        .border(1.dp, c.outlineSoft, RoundedCornerShape(CastleThemeExt.style.tileRadius)),
                )
                if (animate) {
                    Canvas(Modifier.size(frame)) {
                        val w = this.size.width
                        val seg = w * 0.28f
                        val x = (w + seg) * phase - seg
                        val start = x.coerceAtLeast(0f)
                        val end = (x + seg).coerceAtMost(w)
                        val line = 2.dp.toPx()
                        if (end > start) drawRect(accent, topLeft = Offset(start, this.size.height - line), size = Size(end - start, line))
                    }
                }
            }
            Look.CINEMA, Look.SIGNAL -> {
                if (look == Look.CINEMA) AmbientGlow(accent, Modifier.size(size), alpha = 0.3f, blur = 48.dp)
                Canvas(Modifier.fillMaxSize()) {
                    val center = Offset(this.size.width / 2f, this.size.height / 2f)
                    val maxR = this.size.minDimension / 2f
                    val rings = 3
                    for (i in 0 until rings) {
                        val base = (i + 1f) / rings
                        val t = if (animate) ((base + phase) % 1f) else base
                        val r = maxR * (0.36f + 0.64f * t)
                        val alpha = if (animate) (1f - t) * 0.55f else 0.5f - i * 0.14f
                        drawCircle(accent.copy(alpha = alpha.coerceIn(0f, 1f)), radius = r, center = center, style = Stroke(width = 1.5.dp.toPx()))
                    }
                }
            }
        }
        val disc = size * 0.34f
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(disc)
                .clip(if (look == Look.GALLERY) RoundedCornerShape(CastleThemeExt.style.tileRadius) else CircleShape)
                .background(if (look == Look.GALLERY) Color.Transparent else c.surface2),
        ) {
            when (art) {
                StateArt.SEARCHING -> CastleMark(size = disc * 0.5f)
                else -> Icon(
                    painterResource(
                        when (art) {
                            StateArt.NO_WIFI -> R.drawable.ic_wifi_off
                            StateArt.PERMISSION -> R.drawable.ic_lock
                            StateArt.ERROR -> R.drawable.ic_alert
                            else -> R.drawable.ic_screen
                        },
                    ),
                    contentDescription = null,
                    tint = if (look == Look.GALLERY) c.text else accent,
                    modifier = Modifier.size(disc * 0.46f),
                )
            }
        }
    }
}

/**
 * A designed state (empty, permission, offline, error, discovering): illustration, title,
 * sentence, optional numbered causes and actions. Gallery sets it flush left like an
 * editorial page; Cinema and Signal centre it.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun StatePanel(
    art: StateArt,
    title: String,
    body: String?,
    modifier: Modifier = Modifier,
    causes: List<String> = emptyList(),
    illustrationSize: Dp = 168.dp,
    actions: (@Composable () -> Unit)? = null,
) {
    val c = CastleThemeExt.colors
    val style = CastleThemeExt.style
    val left = style.hairlines
    Column(
        modifier.fillMaxWidth().padding(vertical = 16.dp),
        horizontalAlignment = if (left) Alignment.Start else Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        StateIllustration(art, size = illustrationSize)
        Text(
            title,
            style = style.sheetTitle,
            color = c.text,
            textAlign = if (left) TextAlign.Start else TextAlign.Center,
            modifier = Modifier.semantics { heading() },
        )
        if (body != null) {
            Text(
                body, color = c.textSecondary, fontSize = 15.sp, lineHeight = 22.sp,
                textAlign = if (left) TextAlign.Start else TextAlign.Center,
            )
        }
        if (causes.isNotEmpty()) CauseList(causes, Modifier.fillMaxWidth().padding(top = 4.dp))
        if (actions != null) {
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(10.dp, if (left) Alignment.Start else Alignment.CenterHorizontally),
                verticalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier.fillMaxWidth().padding(top = 8.dp),
            ) { actions() }
        }
    }
}
