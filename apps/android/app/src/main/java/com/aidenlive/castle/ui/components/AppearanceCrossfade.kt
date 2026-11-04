package com.aidenlive.castle.ui.components

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.layout.ContentScale
import com.aidenlive.castle.data.settings.Appearance
import com.aidenlive.castle.ui.theme.CastleMotion
import kotlinx.coroutines.CancellationException

/**
 * Applies a new look or colour at once, with a cross-fade: the last frame of the old
 * appearance is captured from a graphics layer, the new appearance is composed underneath,
 * and the captured frame fades out over it. The app is composed only once, so screen state,
 * scroll positions and ViewModels carry over untouched.
 */
@Composable
fun AppearanceCrossfade(target: Appearance, content: @Composable (Appearance) -> Unit) {
    var applied by remember { mutableStateOf(target) }
    var snapshot by remember { mutableStateOf<ImageBitmap?>(null) }
    val fade = remember { Animatable(0f) }
    val layer = rememberGraphicsLayer()

    LaunchedEffect(target) {
        if (target == applied) return@LaunchedEffect
        snapshot = try {
            layer.toImageBitmap()
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            null
        }
        fade.snapTo(1f)
        applied = target
        fade.animateTo(0f, tween(CastleMotion.durationSlow, easing = FastOutSlowInEasing))
        snapshot = null
    }

    Box(Modifier.fillMaxSize()) {
        Box(
            Modifier
                .fillMaxSize()
                .drawWithContent {
                    layer.record { this@drawWithContent.drawContent() }
                    drawLayer(layer)
                },
        ) {
            content(applied)
        }
        snapshot?.let { frame ->
            Image(
                bitmap = frame,
                contentDescription = null,
                contentScale = ContentScale.FillBounds,
                modifier = Modifier.fillMaxSize().graphicsLayer { alpha = fade.value },
            )
        }
    }
}
