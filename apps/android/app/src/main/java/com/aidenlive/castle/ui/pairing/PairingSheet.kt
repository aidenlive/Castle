package com.aidenlive.castle.ui.pairing

import android.content.Intent
import android.net.Uri
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.keyframes
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.aidenlive.castle.BuildConfig
import com.aidenlive.castle.R
import com.aidenlive.castle.ui.common.resolve
import com.aidenlive.castle.ui.components.ButtonKind
import com.aidenlive.castle.ui.components.CastleButton
import com.aidenlive.castle.ui.components.CastleNotice
import com.aidenlive.castle.ui.components.LoadingLine
import com.aidenlive.castle.ui.components.NoticeTone
import com.aidenlive.castle.ui.components.SheetTitle
import com.aidenlive.castle.ui.components.StatusDot
import com.aidenlive.castle.ui.components.rememberHaptics
import com.aidenlive.castle.ui.theme.CastleThemeExt
import kotlinx.coroutines.delay
import kotlin.math.roundToInt

/** Sheet content (inside CastleSheet). A successful pair gets a short success moment and a confirm haptic before moving on. */
@Composable
fun PairingSheet(vm: PairingViewModel, onDone: (receiverId: String) -> Unit, onCancel: () -> Unit) {
    val state by vm.state.collectAsStateWithLifecycle()
    val haptics = rememberHaptics()
    val reduced = CastleThemeExt.reducedMotion
    LaunchedEffect(state) {
        val done = state as? PairUi.Done ?: return@LaunchedEffect
        haptics.confirm()
        delay(if (reduced) 500L else 1100L)
        onDone(done.receiverId)
    }
    PairingContent(state, vm::onPinChange, vm::newPin, vm::begin, onCancel)
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun PairingContent(
    state: PairUi,
    onPin: (String) -> Unit,
    onNewPin: () -> Unit,
    onRetry: () -> Unit,
    onCancel: () -> Unit,
) {
    val c = CastleThemeExt.colors
    Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
        if (state !is PairUi.Done) SheetTitle(stringResource(R.string.pair_title, state.name))
        when (state) {
            is PairUi.Launching -> LoadingLine(stringResource(R.string.channel_launching, state.name))
            is PairUi.Requesting -> LoadingLine(stringResource(R.string.pair_starting))
            is PairUi.CodeConfirming -> LoadingLine(stringResource(R.string.pair_code_body))
            is PairUi.Done -> PairedMoment(state.name)
            is PairUi.EnterPin -> {
                Text(stringResource(R.string.pair_body), color = c.textSecondary, fontSize = 16.sp, lineHeight = 22.sp)
                PinCells(state.pin, state.shake, enabled = !state.confirming, onChange = onPin)
                if (state.confirming) LoadingLine(stringResource(R.string.pair_confirming))
                state.error?.let {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        StatusDot(c.error)
                        Text(
                            it.resolve(), color = c.errorText, fontSize = 15.sp,
                            modifier = Modifier.semantics { liveRegion = LiveRegionMode.Assertive },
                        )
                    }
                }
            }
            is PairUi.Expired -> {
                CastleNotice(state.text.resolve(), null, NoticeTone.WARNING)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    CastleButton(stringResource(R.string.pair_new_pin), onNewPin)
                    CastleButton(stringResource(R.string.cancel), onCancel, kind = ButtonKind.SECONDARY)
                }
            }
            is PairUi.ChannelProblem -> ChannelProblem(state, onRetry, onCancel)
            is PairUi.Failed -> {
                CastleNotice(state.text.resolve(), null, NoticeTone.ERROR)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    CastleButton(stringResource(R.string.retry), onRetry)
                    CastleButton(stringResource(R.string.cancel), onCancel, kind = ButtonKind.SECONDARY)
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ChannelProblem(state: PairUi.ChannelProblem, onRetry: () -> Unit, onCancel: () -> Unit) {
    val context = LocalContext.current
    val (title, body) = when (state.problem) {
        PairUi.ChannelProblem.Problem.LIMITED_MODE -> stringResource(R.string.channel_limited_title) to stringResource(R.string.channel_limited_body)
        PairUi.ChannelProblem.Problem.NOT_INSTALLED -> stringResource(R.string.channel_not_installed_title) to stringResource(R.string.channel_not_installed_body)
        PairUi.ChannelProblem.Problem.NO_ANSWER -> stringResource(R.string.channel_no_answer, state.name) to null
        PairUi.ChannelProblem.Problem.FAILED -> stringResource(R.string.channel_failed, state.detail ?: "") to null
    }
    CastleNotice(title, body, NoticeTone.WARNING)
    FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        CastleButton(stringResource(R.string.retry), onRetry)
        // The store link exists only once the channel is published; until then the steps above stand alone.
        if (state.problem == PairUi.ChannelProblem.Problem.NOT_INSTALLED && BuildConfig.CASTLE_ROKU_STORE_URL.isNotEmpty()) {
            CastleButton(
                stringResource(R.string.channel_get),
                { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(BuildConfig.CASTLE_ROKU_STORE_URL))) },
                kind = ButtonKind.SECONDARY,
            )
        } else {
            CastleButton(stringResource(R.string.cancel), onCancel, kind = ButtonKind.SECONDARY)
        }
    }
}

/**
 * The success moment: a check in a disc that springs in with a ring spreading from it,
 * and "Paired with <TV>". With reduced motion it simply appears.
 */
@Composable
private fun PairedMoment(name: String) {
    val c = CastleThemeExt.colors
    val reduced = CastleThemeExt.reducedMotion
    val scale = remember { Animatable(if (reduced) 1f else 0.4f) }
    val ring = remember { Animatable(if (reduced) 1f else 0f) }
    LaunchedEffect(Unit) {
        if (!reduced) {
            scale.animateTo(1f, spring(dampingRatio = Spring.DampingRatioMediumBouncy, stiffness = Spring.StiffnessLow))
        }
    }
    LaunchedEffect(Unit) {
        if (!reduced) ring.animateTo(1f, tween(900))
    }
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(20.dp),
        modifier = Modifier.fillMaxWidth().padding(vertical = 12.dp).semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
    ) {
        Box(contentAlignment = Alignment.Center, modifier = Modifier.size(140.dp)) {
            Canvas(Modifier.fillMaxSize()) {
                val r = size.minDimension / 2f * (0.5f + 0.5f * ring.value)
                drawCircle(c.success.copy(alpha = (1f - ring.value) * 0.6f + 0.1f), radius = r, center = Offset(size.width / 2f, size.height / 2f), style = Stroke(width = 2.dp.toPx()))
            }
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .graphicsLayer {
                        scaleX = scale.value
                        scaleY = scale.value
                    }
                    .size(76.dp)
                    .clip(CircleShape)
                    .background(c.success),
            ) {
                Icon(painterResource(R.drawable.ic_check), contentDescription = null, tint = c.inverseText, modifier = Modifier.size(36.dp))
            }
        }
        Text(
            stringResource(R.string.pair_done, name), style = CastleThemeExt.style.sheetTitle, color = c.text, textAlign = TextAlign.Center,
        )
    }
}

/**
 * Four big digit cells over one hidden numeric field: TalkBack reads it as a single "PIN"
 * field with progress; the cells shake on a wrong PIN unless animations are off.
 */
@Composable
fun PinCells(pin: String, shake: Int, enabled: Boolean, onChange: (String) -> Unit) {
    val c = CastleThemeExt.colors
    val style = CastleThemeExt.style
    val focus = remember { FocusRequester() }
    val offset = remember { Animatable(0f) }
    val reduceMotion = CastleThemeExt.reducedMotion
    LaunchedEffect(Unit) { focus.requestFocus() }
    LaunchedEffect(shake) {
        if (shake > 0 && !reduceMotion) {
            offset.animateTo(0f, keyframes {
                durationMillis = 360
                -14f at 60; 14f at 120; -10f at 180; 10f at 240; -4f at 300
            })
        }
    }
    val label = stringResource(R.string.pair_pin_field)
    val progress = stringResource(R.string.pair_pin_progress, pin.length)
    val shape = RoundedCornerShape(if (style.hairlines) style.tileRadius else 18.dp)
    BasicTextField(
        value = pin,
        onValueChange = onChange,
        enabled = enabled,
        singleLine = true,
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
        modifier = Modifier
            .focusRequester(focus)
            .semantics {
                contentDescription = label
                stateDescription = progress
            },
        decorationBox = {
            Row(
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.offset { IntOffset(offset.value.roundToInt(), 0) },
            ) {
                for (i in 0 until 4) {
                    val ch = pin.getOrNull(i)?.toString() ?: ""
                    val active = i == pin.length && enabled
                    Box(
                        contentAlignment = Alignment.Center,
                        modifier = Modifier
                            .widthIn(min = 64.dp)
                            .heightIn(min = 84.dp)
                            .clip(shape)
                            .background(if (style.dark) c.surface2 else c.surface)
                            .border(
                                width = if (active) 2.dp else 1.dp,
                                color = if (active) c.primary else if (style.dark) c.text.copy(alpha = 0.12f) else c.border,
                                shape = shape,
                            ),
                    ) {
                        if (ch.isNotEmpty()) {
                            Text(ch, color = c.text, fontSize = 40.sp, fontWeight = FontWeight(500), textAlign = TextAlign.Center)
                        } else if (active) {
                            Box(Modifier.size(width = 2.dp, height = 36.dp).background(c.primary))
                        }
                    }
                }
            }
        },
    )
}
