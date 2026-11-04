package com.aidenlive.castle.ui.components

import android.graphics.Bitmap
import android.os.Build
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.BlurredEdgeTreatment
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.aidenlive.castle.ui.theme.CastlePalette
import java.util.Random

/**
 * Whether Modifier.blur can be used: Android 12+ (RenderEffect). Off under Robolectric, whose
 * graphics stubs have no RenderEffect, so JVM UI tests take the gradient path.
 */
val blurAvailable: Boolean = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && Build.FINGERPRINT?.startsWith("robolectric") != true

/** Families used for generated artwork: the palette's colour families (never neutral). */
private val ART_FAMILIES = listOf(
    "sky", "amber", "red", "teal", "pink", "violet", "orange", "emerald", "blue", "yellow", "cyan", "purple", "lime", "indigo", "green",
)

private fun paletteColor(family: String, step: Int): Color =
    CastlePalette.families[family]?.get(step) ?: CastlePalette.families["neutral"]?.get(500) ?: Color.Gray

/**
 * The flat geometric composition drawn for content without artwork (Neue-artwork style, as
 * in the look references): a ground, a large disc rising from the bottom, a pill across the
 * top and sometimes a band. Deterministic: the same [seed] (an item or receiver id) always
 * gives the same picture.
 */
@Immutable
data class GeneratedArt(
    val ground: Color,
    val disc: Color,
    val pill: Color,
    val band: Color?,
    val discX: Float,
    val discY: Float,
    val discR: Float,
    val pillY: Float,
    val pillH: Float,
    val pillLeft: Float,
    val bandH: Float,
) {
    companion object {
        fun from(seed: String): GeneratedArt {
            val rnd = Random(seed.hashCode().toLong() * 31 + 7)
            val start = rnd.nextInt(ART_FAMILIES.size)
            val f1 = ART_FAMILIES[start]
            val f2 = ART_FAMILIES[(start + 1 + rnd.nextInt(4)) % ART_FAMILIES.size]
            val f3 = ART_FAMILIES[(start + 5 + rnd.nextInt(4)) % ART_FAMILIES.size]
            val f4 = ART_FAMILIES[(start + 9 + rnd.nextInt(4)) % ART_FAMILIES.size]
            return GeneratedArt(
                ground = paletteColor(f1, if (rnd.nextBoolean()) 300 else 200),
                disc = paletteColor(f2, 400),
                pill = paletteColor(f3, 400),
                band = if (rnd.nextInt(3) == 0) null else paletteColor(f4, 600),
                discX = 0.25f + rnd.nextFloat() * 0.3f,
                discY = 0.82f + rnd.nextFloat() * 0.2f,
                discR = 0.34f + rnd.nextFloat() * 0.14f,
                pillY = 0.14f + rnd.nextFloat() * 0.2f,
                pillH = 0.15f + rnd.nextFloat() * 0.06f,
                pillLeft = 0.3f + rnd.nextFloat() * 0.25f,
                bandH = 0.2f + rnd.nextFloat() * 0.08f,
            )
        }
    }
}

/** Draws [GeneratedArt] for [seed], filling the modifier's bounds. Decorative. */
@Composable
fun GeneratedArtwork(seed: String, modifier: Modifier = Modifier) {
    val art = remember(seed) { GeneratedArt.from(seed) }
    Canvas(modifier.clearAndSetSemantics { }) {
        val w = size.width
        val h = size.height
        val m = minOf(w, h)
        drawRect(art.ground)
        drawCircle(art.disc, radius = m * art.discR * 1.3f, center = Offset(w * art.discX, h * art.discY))
        val pillH = h * art.pillH
        drawRoundRect(
            color = art.pill.copy(alpha = 0.9f),
            topLeft = Offset(w * art.pillLeft, h * art.pillY),
            size = Size(w * 0.8f, pillH),
            cornerRadius = CornerRadius(pillH / 2f, pillH / 2f),
        )
        art.band?.let { band ->
            val bh = h * art.bandH
            drawRect(band, topLeft = Offset(0f, h - bh), size = Size(w, bh))
        }
    }
}

/** The dominant colour of [seed]'s generated artwork: its ground. */
fun generatedTone(seed: String): Color = GeneratedArt.from(seed).ground

/**
 * Real artwork when there is a bitmap, generated artwork otherwise. [contentDescription]
 * names the item ("Artwork: Beach, July").
 */
@Composable
fun Artwork(bitmap: ImageBitmap?, seed: String, modifier: Modifier = Modifier, contentDescription: String? = null) {
    val m = if (contentDescription != null) modifier.semantics { this.contentDescription = contentDescription } else modifier.clearAndSetSemantics { }
    Box(m) {
        if (bitmap != null) {
            Image(bitmap, contentDescription = null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
        } else {
            GeneratedArtwork(seed, Modifier.fillMaxSize())
        }
    }
}

/** Average colour of a bitmap (a 1 × 1 downscale), or null if it can't be read. */
fun averageColor(bitmap: ImageBitmap): Color? = try {
    val src = bitmap.asAndroidBitmap()
    val readable = if (src.config == Bitmap.Config.HARDWARE) src.copy(Bitmap.Config.ARGB_8888, false) else src
    val one = Bitmap.createScaledBitmap(readable, 1, 1, true)
    Color(one.getPixel(0, 0))
} catch (_: Exception) {
    null
}

/** The content colour for backdrops and glows: the artwork's average, else the generated ground. */
@Composable
fun rememberContentTone(bitmap: ImageBitmap?, seed: String): Color =
    remember(bitmap, seed) { bitmap?.let { averageColor(it) } ?: generatedTone(seed) }

/**
 * A soft circle of light. On Android 12+ a blurred disc (Modifier.blur); below, where blur
 * is unavailable, the same light as a radial gradient. Decorative.
 */
@Composable
fun AmbientGlow(color: Color, modifier: Modifier = Modifier, alpha: Float = 0.22f, blur: Dp = 90.dp) {
    if (blurAvailable) {
        Box(
            modifier
                .clearAndSetSemantics { }
                .blur(blur, BlurredEdgeTreatment.Unbounded)
                .graphicsLayer { this.alpha = alpha }
                .clip(CircleShape)
                .background(color),
        )
    } else {
        Box(
            modifier
                .clearAndSetSemantics { }
                .background(Brush.radialGradient(listOf(color.copy(alpha = alpha * 1.4f), color.copy(alpha = alpha * 0.5f), Color.Transparent))),
        )
    }
}

/**
 * Cinema's content-coloured backdrop: the artwork itself, enlarged and blurred (Android 12+),
 * or two radial pools of its colours below 12. A scrim to the page colour sits on top.
 */
@Composable
fun BlurredBackdrop(bitmap: ImageBitmap?, seed: String, tone: Color, page: Color, modifier: Modifier = Modifier) {
    Box(modifier.clearAndSetSemantics { }) {
        if (blurAvailable) {
            Box(
                Modifier
                    .fillMaxSize()
                    .graphicsLayer {
                        scaleX = 1.4f
                        scaleY = 1.4f
                        alpha = 0.9f
                    }
                    .blur(70.dp, BlurredEdgeTreatment.Rectangle),
            ) {
                Artwork(bitmap, seed, Modifier.fillMaxSize())
            }
        } else {
            val art = remember(seed) { GeneratedArt.from(seed) }
            Box(
                Modifier
                    .fillMaxSize()
                    .background(tone.copy(alpha = 0.85f))
                    .background(Brush.radialGradient(listOf(art.disc.copy(alpha = 0.55f), Color.Transparent), center = Offset(300f, 1200f), radius = 900f))
                    .background(Brush.radialGradient(listOf(art.pill.copy(alpha = 0.45f), Color.Transparent), center = Offset(900f, 450f), radius = 700f)),
            )
        }
        Box(
            Modifier
                .fillMaxSize()
                .background(
                    Brush.verticalGradient(
                        0f to page.copy(alpha = 0.2f),
                        0.55f to page.copy(alpha = 0.55f),
                        1f to page,
                    ),
                ),
        )
    }
}
