package com.aidenlive.castle.ui.components

import android.os.Build
import android.view.HapticFeedbackConstants
import android.view.View
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.AnimatedVisibilityScope
import androidx.compose.animation.SharedTransitionScope
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.dp
import com.aidenlive.castle.ui.theme.CastleMotion
import com.aidenlive.castle.ui.theme.LocalReducedMotion
import kotlinx.coroutines.delay

/** Haptics (spec, Appearance › Motion): a confirm on Cast and on a successful pair, a tick while scrubbing. */
class CastleHaptics(private val view: View) {
    fun confirm() {
        view.performHapticFeedback(if (Build.VERSION.SDK_INT >= 30) HapticFeedbackConstants.CONFIRM else HapticFeedbackConstants.VIRTUAL_KEY)
    }

    fun tick() {
        view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
    }
}

@Composable
fun rememberHaptics(): CastleHaptics {
    val view = LocalView.current
    return remember(view) { CastleHaptics(view) }
}

/** Scales a control down slightly while pressed. Off with reduced motion. */
fun Modifier.pressScale(interactionSource: InteractionSource, enabled: Boolean = true): Modifier = composed {
    val pressed by interactionSource.collectIsPressedAsState()
    val reduced = LocalReducedMotion.current
    val scale by animateFloatAsState(
        targetValue = if (pressed && enabled && !reduced) 0.96f else 1f,
        animationSpec = spring(dampingRatio = Spring.DampingRatioMediumBouncy, stiffness = Spring.StiffnessMedium),
        label = "pressScale",
    )
    graphicsLayer {
        scaleX = scale
        scaleY = scale
    }
}

/**
 * Remembers which items have already appeared, so that a TV found later animates in on its
 * own while those already shown stay put (and rows scrolled back into view don't replay).
 */
class StaggerState {
    internal val seen = HashSet<Any>()
}

@Composable
fun rememberStaggerState(): StaggerState = remember { StaggerState() }

/**
 * A short staggered entrance: [index] sets the delay. Rises and scales in; with reduced
 * motion it only fades.
 */
fun Modifier.staggerIn(state: StaggerState, key: Any, index: Int): Modifier = composed {
    val reduced = LocalReducedMotion.current
    val already = remember(key) { !state.seen.add(key) }
    val progress = remember(key) { Animatable(if (already) 1f else 0f) }
    LaunchedEffect(key) {
        if (progress.value < 1f) {
            if (!reduced) delay(index.coerceIn(0, 8) * 55L)
            progress.animateTo(1f, tween(if (reduced) CastleMotion.durationNormal else CastleMotion.durationSlow, easing = FastOutSlowInEasing))
        }
    }
    graphicsLayer {
        val p = progress.value
        alpha = p
        if (!reduced) {
            val s = 0.9f + 0.1f * p
            scaleX = s
            scaleY = s
            translationY = (1f - p) * 20.dp.toPx()
        }
    }
}

/**
 * The shared-element scope of the compact screen stack (CastleApp): the tapped TV card grows
 * into Now Playing. Null where there is no transition (wide layouts, previews, reduced motion).
 */
@OptIn(ExperimentalSharedTransitionApi::class)
val LocalSharedTransitionScope = staticCompositionLocalOf<SharedTransitionScope?> { null }

/** The AnimatedContent scope of the current screen in the compact stack. */
val LocalScreenAnimationScope = staticCompositionLocalOf<AnimatedVisibilityScope?> { null }

/** The shared-element key that ties a TV's card on Home to Now Playing for that TV. */
fun receiverSharedKey(receiverId: String): String = "receiver:$receiverId"

/**
 * Marks this element as the TV [receiverId]'s shared bounds. A no-op without a shared scope
 * (wide layouts, previews) and with reduced motion, where screens simply cross-fade.
 */
@OptIn(ExperimentalSharedTransitionApi::class)
fun Modifier.receiverSharedBounds(receiverId: String?): Modifier = composed {
    val shared = LocalSharedTransitionScope.current
    val animated = LocalScreenAnimationScope.current
    if (receiverId == null || shared == null || animated == null || LocalReducedMotion.current) {
        Modifier
    } else {
        with(shared) {
            Modifier.sharedBounds(
                sharedContentState = rememberSharedContentState(key = receiverSharedKey(receiverId)),
                animatedVisibilityScope = animated,
            )
        }
    }
}
