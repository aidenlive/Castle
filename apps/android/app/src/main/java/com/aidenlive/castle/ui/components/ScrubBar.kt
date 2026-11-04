package com.aidenlive.castle.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin

/** How the linear scrubber is drawn: Cinema's thick bar with a haloed thumb, Gallery's hairline with a tick. */
enum class ScrubStyle { BAR, HAIRLINE }

/** Ticks once each time the value crosses one of [steps] notches while dragging. */
private class TickTracker(private val steps: Int) {
    private var last = -1
    fun update(value: Float, haptics: CastleHaptics) {
        val notch = (value * steps).toInt()
        if (last != -1 && notch != last) haptics.tick()
        last = notch
    }

    fun reset() {
        last = -1
    }
}

/**
 * The playback scrubber: an adjustable control (TalkBack: [label], [stateText], volume keys
 * adjust it) with tap-to-seek and drag. [value] is 0..1; [onValueChange] reports the
 * dragged value; [onValueChangeFinished] commits it. A light tick plays as it moves.
 */
@Composable
fun ScrubBar(
    value: Float,
    onValueChange: (Float) -> Unit,
    onValueChangeFinished: () -> Unit,
    label: String,
    stateText: String,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    style: ScrubStyle = ScrubStyle.BAR,
    activeColor: Color,
    trackColor: Color,
    steps: Int = 40,
) {
    val haptics = rememberHaptics()
    val change by rememberUpdatedState(onValueChange)
    val finish by rememberUpdatedState(onValueChangeFinished)
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    var dragging by remember { mutableStateOf(false) }
    val ticks = remember(steps) { TickTracker(steps) }
    val v = value.coerceIn(0f, 1f)

    fun fractionAt(x: Float, width: Int): Float {
        val f = if (width <= 0) 0f else (x / width).coerceIn(0f, 1f)
        return if (rtl) 1f - f else f
    }

    Box(
        modifier
            .fillMaxWidth()
            .height(48.dp)
            .semantics {
                contentDescription = label
                stateDescription = stateText
                progressBarRangeInfo = ProgressBarRangeInfo(v, 0f..1f, steps = 0)
                if (enabled) {
                    setProgress { target ->
                        change(target.coerceIn(0f, 1f))
                        finish()
                        true
                    }
                }
            }
            .then(
                if (!enabled) {
                    Modifier
                } else {
                    Modifier
                        .pointerInput(rtl) {
                            detectTapGestures(onTap = { o ->
                                change(fractionAt(o.x, size.width))
                                finish()
                            })
                        }
                        .pointerInput(rtl) {
                            detectHorizontalDragGestures(
                                onDragStart = { o ->
                                    dragging = true
                                    ticks.reset()
                                    change(fractionAt(o.x, size.width))
                                },
                                onDragEnd = {
                                    dragging = false
                                    finish()
                                },
                                onDragCancel = {
                                    dragging = false
                                    finish()
                                },
                            ) { pointer, _ ->
                                pointer.consume()
                                val f = fractionAt(pointer.position.x, size.width)
                                ticks.update(f, haptics)
                                change(f)
                            }
                        }
                },
            ),
    ) {
        Canvas(Modifier.fillMaxSize()) {
            val cy = size.height / 2f
            val w = size.width
            val filled = if (rtl) w * (1f - v) else w * v
            val fillLeft = if (rtl) filled else 0f
            val fillWidth = if (rtl) w - filled else filled
            when (style) {
                ScrubStyle.BAR -> {
                    val h = 6.dp.toPx()
                    val r = CornerRadius(h / 2f, h / 2f)
                    drawRoundRect(trackColor, topLeft = Offset(0f, cy - h / 2f), size = Size(w, h), cornerRadius = r)
                    drawRoundRect(activeColor, topLeft = Offset(fillLeft, cy - h / 2f), size = Size(fillWidth, h), cornerRadius = r)
                    if (enabled) {
                        val thumb = (if (dragging) 10.dp else 8.dp).toPx()
                        drawCircle(activeColor.copy(alpha = 0.15f), radius = thumb + 6.dp.toPx(), center = Offset(filled, cy))
                        drawCircle(activeColor, radius = thumb, center = Offset(filled, cy))
                    }
                }
                ScrubStyle.HAIRLINE -> {
                    val h = 2.dp.toPx()
                    drawRect(trackColor, topLeft = Offset(0f, cy - h / 2f), size = Size(w, h))
                    drawRect(activeColor, topLeft = Offset(fillLeft, cy - h / 2f), size = Size(fillWidth, h))
                    if (enabled) {
                        val tick = (if (dragging) 22.dp else 16.dp).toPx()
                        drawRect(activeColor, topLeft = Offset(filled - h / 2f, cy - tick / 2f), size = Size(h, tick))
                    }
                }
            }
        }
    }
}

/**
 * Signal's ring: progress as an arc around circular content, with a thumb that can be dragged
 * around the ring to seek. Same semantics as [ScrubBar]. [content] is clipped to a circle
 * inset [inset] from the ring.
 */
@Composable
fun RingScrubber(
    value: Float,
    onValueChange: (Float) -> Unit,
    onValueChangeFinished: () -> Unit,
    label: String,
    stateText: String,
    activeColor: Color,
    trackColor: Color,
    thumbColor: Color,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    stroke: Dp = 6.dp,
    inset: Dp = 26.dp,
    steps: Int = 60,
    content: @Composable BoxScope.() -> Unit,
) {
    val haptics = rememberHaptics()
    val change by rememberUpdatedState(onValueChange)
    val finish by rememberUpdatedState(onValueChangeFinished)
    val current by rememberUpdatedState(value.coerceIn(0f, 1f))
    var dragging by remember { mutableStateOf(false) }
    var lastQuadrant by remember { mutableIntStateOf(0) }
    val ticks = remember(steps) { TickTracker(steps) }
    val v = value.coerceIn(0f, 1f)

    Box(
        modifier
            .aspectRatio(1f)
            .semantics {
                contentDescription = label
                stateDescription = stateText
                progressBarRangeInfo = ProgressBarRangeInfo(v, 0f..1f, steps = 0)
                if (enabled) {
                    setProgress { target ->
                        change(target.coerceIn(0f, 1f))
                        finish()
                        true
                    }
                }
            }
            .then(
                if (!enabled) {
                    Modifier
                } else {
                    Modifier.pointerInput(Unit) {
                        val thumbR = 10.dp.toPx()
                        fun angleFraction(o: Offset): Float {
                            val cx = size.width / 2f
                            val cy = size.height / 2f
                            // 0 at twelve o'clock, growing clockwise.
                            var deg = Math.toDegrees(atan2((o.y - cy).toDouble(), (o.x - cx).toDouble())).toFloat() + 90f
                            if (deg < 0f) deg += 360f
                            return (deg / 360f).coerceIn(0f, 1f)
                        }
                        fun onRing(o: Offset): Boolean {
                            val r = size.width / 2f - thumbR
                            val d = hypot(o.x - size.width / 2f, o.y - size.height / 2f)
                            return d > r - 44.dp.toPx() && d < r + 28.dp.toPx()
                        }
                        var active = false
                        detectDragGestures(
                            onDragStart = { o ->
                                active = onRing(o)
                                if (active) {
                                    dragging = true
                                    ticks.reset()
                                    lastQuadrant = (current * 4).toInt().coerceIn(0, 3)
                                }
                            },
                            onDragEnd = {
                                if (active) finish()
                                active = false
                                dragging = false
                            },
                            onDragCancel = {
                                if (active) finish()
                                active = false
                                dragging = false
                            },
                        ) { pointer, _ ->
                            if (!active) return@detectDragGestures
                            pointer.consume()
                            var f = angleFraction(pointer.position)
                            val q = (f * 4).toInt().coerceIn(0, 3)
                            // Don't wrap past twelve o'clock: hold at the end or the start instead.
                            if (lastQuadrant == 3 && q == 0) f = 1f
                            if (lastQuadrant == 0 && q == 3) f = 0f
                            if (f > 0f && f < 1f) lastQuadrant = q
                            ticks.update(f, haptics)
                            change(f)
                        }
                    }
                },
            ),
    ) {
        Canvas(Modifier.fillMaxSize()) {
            val thumbR = (if (dragging) 13.dp else 10.dp).toPx()
            val r = size.minDimension / 2f - 10.dp.toPx()
            val c = Offset(size.width / 2f, size.height / 2f)
            val sw = stroke.toPx()
            drawCircle(trackColor, radius = r, center = c, style = Stroke(width = sw))
            drawArc(
                color = activeColor,
                startAngle = -90f,
                sweepAngle = 360f * v,
                useCenter = false,
                topLeft = Offset(c.x - r, c.y - r),
                size = Size(r * 2, r * 2),
                style = Stroke(width = sw, cap = StrokeCap.Round),
            )
            if (enabled) {
                val a = (-90f + 360f * v) * (PI / 180.0)
                val p = Offset(c.x + r * cos(a).toFloat(), c.y + r * sin(a).toFloat())
                drawCircle(thumbColor, radius = thumbR, center = p)
            }
        }
        Box(
            Modifier
                .fillMaxSize()
                .padding(inset)
                .clip(CircleShape),
            content = content,
        )
    }
}
