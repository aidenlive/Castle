package com.aidenlive.castle.ui.pairing

import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.keyframes
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.aidenlive.castle.BuildConfig
import com.aidenlive.castle.R
import com.aidenlive.castle.ui.common.Notice
import com.aidenlive.castle.ui.common.NoticeTone
import com.aidenlive.castle.ui.common.resolve
import com.aidenlive.castle.ui.theme.CastleSpace
import kotlin.math.roundToInt

@Composable
fun PairingSheet(vm: PairingViewModel, onDone: (receiverId: String) -> Unit, onCancel: () -> Unit) {
    val state by vm.state.collectAsStateWithLifecycle()
    LaunchedEffect(state) { (state as? PairUi.Done)?.let { onDone(it.receiverId) } }
    PairingContent(state, vm::onPinChange, vm::newPin, vm::begin, onCancel)
}

@Composable
fun PairingContent(
    state: PairUi,
    onPin: (String) -> Unit,
    onNewPin: () -> Unit,
    onRetry: () -> Unit,
    onCancel: () -> Unit,
) {
    Column(
        Modifier.padding(horizontal = CastleSpace.s5).padding(bottom = CastleSpace.s7),
        verticalArrangement = Arrangement.spacedBy(CastleSpace.s4),
    ) {
        Text(stringResource(R.string.pair_title, state.name), style = MaterialTheme.typography.headlineSmall)
        when (state) {
            is PairUi.Launching -> Progress(stringResource(R.string.channel_launching, state.name))
            is PairUi.Requesting -> Progress(stringResource(R.string.pair_starting))
            is PairUi.CodeConfirming -> Progress(stringResource(R.string.pair_code_body))
            is PairUi.Done -> Progress(stringResource(R.string.pair_done, state.name))
            is PairUi.EnterPin -> {
                Text(stringResource(R.string.pair_body), style = MaterialTheme.typography.bodyLarge)
                PinCells(state.pin, state.shake, enabled = !state.confirming, onChange = onPin)
                if (state.confirming) Progress(stringResource(R.string.pair_confirming))
                state.error?.let {
                    Text(
                        it.resolve(), color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodyMedium,
                        modifier = Modifier.semantics { liveRegion = LiveRegionMode.Assertive },
                    )
                }
            }
            is PairUi.Expired -> {
                Notice(state.text.resolve(), null, NoticeTone.WARNING)
                Row(horizontalArrangement = Arrangement.spacedBy(CastleSpace.s2)) {
                    Button(onClick = onNewPin, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.pair_new_pin)) }
                    OutlinedButton(onClick = onCancel, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.cancel)) }
                }
            }
            is PairUi.ChannelProblem -> ChannelProblem(state, onRetry, onCancel)
            is PairUi.Failed -> {
                Notice(state.text.resolve(), null, NoticeTone.ERROR)
                Row(horizontalArrangement = Arrangement.spacedBy(CastleSpace.s2)) {
                    Button(onClick = onRetry, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.retry)) }
                    OutlinedButton(onClick = onCancel, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.cancel)) }
                }
            }
        }
    }
}

@Composable
private fun ChannelProblem(state: PairUi.ChannelProblem, onRetry: () -> Unit, onCancel: () -> Unit) {
    val context = LocalContext.current
    val (title, body) = when (state.problem) {
        PairUi.ChannelProblem.Problem.LIMITED_MODE -> stringResource(R.string.channel_limited_title) to stringResource(R.string.channel_limited_body)
        PairUi.ChannelProblem.Problem.NOT_INSTALLED -> stringResource(R.string.channel_not_installed_title) to stringResource(R.string.channel_not_installed_body)
        PairUi.ChannelProblem.Problem.NO_ANSWER -> stringResource(R.string.channel_no_answer, state.name) to null
        PairUi.ChannelProblem.Problem.FAILED -> stringResource(R.string.channel_failed, state.detail ?: "") to null
    }
    Notice(title, body, NoticeTone.WARNING)
    Row(horizontalArrangement = Arrangement.spacedBy(CastleSpace.s2)) {
        Button(onClick = onRetry, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.retry)) }
        // The store link exists only once the channel is published; until then the steps above stand alone.
        if (state.problem == PairUi.ChannelProblem.Problem.NOT_INSTALLED && BuildConfig.CASTLE_ROKU_STORE_URL.isNotEmpty()) {
            OutlinedButton(
                onClick = { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(BuildConfig.CASTLE_ROKU_STORE_URL))) },
                modifier = Modifier.heightIn(min = 48.dp),
            ) { Text(stringResource(R.string.channel_get)) }
        } else {
            OutlinedButton(onClick = onCancel, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.cancel)) }
        }
    }
}

@Composable
private fun Progress(text: String) {
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite }) {
        CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
        Spacer(Modifier.width(CastleSpace.s3))
        Text(text, style = MaterialTheme.typography.bodyLarge)
    }
}

/**
 * Four digit cells over one hidden numeric field: TalkBack reads it as a single "PIN"
 * field with progress; the cells shake on a wrong PIN unless animations are off.
 */
@Composable
fun PinCells(pin: String, shake: Int, enabled: Boolean, onChange: (String) -> Unit) {
    val context = LocalContext.current
    val focus = remember { FocusRequester() }
    val offset = remember { Animatable(0f) }
    val reduceMotion = remember {
        Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
    }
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
                horizontalArrangement = Arrangement.spacedBy(CastleSpace.s3),
                modifier = Modifier.offset { IntOffset(offset.value.roundToInt(), 0) },
            ) {
                for (i in 0 until 4) {
                    val ch = pin.getOrNull(i)?.toString() ?: ""
                    val active = i == pin.length && enabled
                    Surface(
                        shape = MaterialTheme.shapes.medium,
                        color = MaterialTheme.colorScheme.surfaceContainerHigh,
                        modifier = Modifier
                            .widthIn(min = 56.dp).heightIn(min = 72.dp)
                            .border(
                                width = if (active) 2.dp else 1.dp,
                                color = if (active) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant,
                                shape = MaterialTheme.shapes.medium,
                            ),
                    ) {
                        Box(contentAlignment = Alignment.Center, modifier = Modifier.padding(CastleSpace.s3)) {
                            Text(ch, style = MaterialTheme.typography.displaySmall, textAlign = TextAlign.Center)
                        }
                    }
                }
            }
        },
    )
}
