package com.aidenlive.castle.ui.home

import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.aidenlive.castle.R
import com.aidenlive.castle.ui.PendingShare
import com.aidenlive.castle.ui.common.kindIcon
import com.aidenlive.castle.ui.common.kindLabel
import com.aidenlive.castle.ui.components.ButtonKind
import com.aidenlive.castle.ui.components.Caption
import com.aidenlive.castle.ui.components.CastleButton
import com.aidenlive.castle.ui.components.CastleChip
import com.aidenlive.castle.ui.components.CastleIconButton
import com.aidenlive.castle.ui.components.CastleNotice
import com.aidenlive.castle.ui.components.NoticeTone
import com.aidenlive.castle.ui.components.CastleWordmark
import com.aidenlive.castle.ui.components.category
import com.aidenlive.castle.ui.components.colors
import com.aidenlive.castle.ui.components.receiverSharedBounds
import com.aidenlive.castle.ui.components.rememberStaggerState
import com.aidenlive.castle.ui.components.staggerIn
import com.aidenlive.castle.ui.theme.CastleThemeExt
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.min
import kotlin.math.sin

/** Ring radii as fractions of the ring field's size (B-home: 90, 170, 260, 360 of 390). */
private val RING_FRACTIONS = listOf(0.23f, 0.44f, 0.67f, 0.92f)

/** Angles tried on each ring, in order (degrees; −90 is straight up from the phone). */
private val RING_ANGLES = mapOf(
    1 to listOf(-125f, -55f, -90f, -162f, -18f),
    2 to listOf(-105f, -75f, -140f, -40f, -90f, -170f, -10f),
    3 to listOf(-115f, -65f, -90f, -140f, -40f),
)

/** A TV's place in the field, in dp from its top-left. */
internal data class NodePos(val x: Float, val y: Float)

/**
 * Places TVs on the rings, in discovery order: TVs that can take media now get the nearer
 * ring, those that need setup the farther ones. A slot is skipped if it would overlap a TV
 * already placed, the phone, or the field's edges. Null means "no room" (listed below instead).
 */
internal fun layoutSignalNodes(usable: List<Boolean>, width: Float, height: Float): List<NodePos?> {
    val cx = width / 2f
    val cy = height - 44f
    val base = min(width, height * 1.15f)
    val placed = ArrayList<NodePos>()
    return usable.map { ok ->
        val rings = if (ok) listOf(1, 2, 3) else listOf(2, 3, 1)
        var found: NodePos? = null
        loop@ for (ring in rings) {
            val r = base * RING_FRACTIONS[ring]
            for (deg in RING_ANGLES[ring].orEmpty()) {
                val a = Math.toRadians(deg.toDouble())
                val x = (cx + r * cos(a).toFloat()).coerceIn(56f, width - 56f)
                val y = cy + r * sin(a).toFloat()
                if (y < 44f || y > height - 64f) continue
                if (hypot(x - cx, y - cy) < 84f) continue
                if (placed.any { hypot(it.x - x, it.y - y) < 96f }) continue
                found = NodePos(x, y)
                break@loop
            }
        }
        found?.also { placed += it }
    }
}

/**
 * Signal Home (docs/design/looks/B-home): the cast itself. TVs sit on rings spreading from
 * the phone; tapping one selects it; the bottom card names the selected TV and casts to it.
 */
@Composable
internal fun SignalHome(state: HomeUiState, pending: PendingShare?, actions: HomeActions, modifier: Modifier = Modifier) {
    val c = CastleThemeExt.colors
    val mode = state.mode()
    val all = state.all
    var selectedId by rememberSaveable { mutableStateOf<String?>(null) }
    val selected = all.firstOrNull { it.id == selectedId } ?: state.heroRow() ?: all.firstOrNull()
    var overflowIds by remember { mutableStateOf(emptyList<String>()) }

    Box(modifier.fillMaxSize().background(c.background)) {
        if (mode == HomeMode.EMPTY || mode == HomeMode.OFFLINE) {
            Column(
                Modifier
                    .fillMaxSize()
                    .verticalScroll(rememberScrollState())
                    .windowInsetsPadding(WindowInsets.safeDrawing)
                    .padding(horizontal = 24.dp)
                    .padding(bottom = 32.dp),
            ) {
                SignalHeader(state, actions)
                HomeNotices(state, pending, actions, Modifier.padding(top = 20.dp))
                HomeStatePanel(state, actions, Modifier.padding(top = 24.dp))
            }
            return@Box
        }
        Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing)) {
            Column(Modifier.padding(horizontal = 24.dp)) { SignalHeader(state, actions) }
            BoxWithConstraints(Modifier.weight(1f).fillMaxWidth()) {
                val w = maxWidth.value
                val h = maxHeight.value
                val positions = remember(all.map { it.id to it.usable }, w, h) {
                    if (h < 240f) all.map { null } else layoutSignalNodes(all.map { it.usable }, w, h)
                }
                val selectedPos = selected?.let { s -> positions.getOrNull(all.indexOf(s)) }
                val missing = all.filterIndexed { i, _ -> positions.getOrNull(i) == null }.map { it.id }
                LaunchedEffect(missing) { overflowIds = missing }
                SignalField(scanning = state.scanning, selected = selectedPos, showRings = h >= 240f)
                val stagger = rememberStaggerState()
                all.forEachIndexed { i, row ->
                    val p = positions.getOrNull(i) ?: return@forEachIndexed
                    key(row.id) {
                        SignalNode(
                            row = row,
                            selected = row.id == selected?.id,
                            onSelect = { selectedId = row.id },
                            modifier = Modifier.staggerIn(stagger, row.id, i),
                            x = p.x,
                            y = p.y,
                        )
                    }
                }
            }
            Column(
                Modifier.padding(horizontal = 16.dp).padding(bottom = 16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                HomeNotices(state, pending, actions, Modifier.padding(horizontal = 8.dp))
                if (state.nowPlayingOn != null && all.none { it.state == RowState.PLAYING }) {
                    CastleNotice(stringResource(R.string.home_now_playing, state.nowPlayingOn), state.playingTitle, NoticeTone.INFO) {
                        CastleButton(stringResource(R.string.home_open_now_playing), actions.onOpenNowPlaying, kind = ButtonKind.SECONDARY, height = 44.dp)
                    }
                }
                SignalOverflow(all.filter { it.id in overflowIds }, selected?.id, onSelect = { selectedId = it })
                SignalBottomCard(selected, state, mode, actions)
            }
        }
    }
}

@Composable
private fun SignalHeader(state: HomeUiState, actions: HomeActions) {
    val c = CastleThemeExt.colors
    Column {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth().padding(top = 8.dp)) {
            CastleWordmark()
            Box(Modifier.weight(1f))
            CastleIconButton(painterResource(R.drawable.ic_refresh), stringResource(R.string.home_refresh), actions.onRefresh)
            CastleIconButton(painterResource(R.drawable.ic_add), stringResource(R.string.home_add_by_address), actions.onAddByAddress)
            CastleIconButton(painterResource(R.drawable.ic_settings), stringResource(R.string.settings), actions.onSettings)
        }
        val n = state.all.size
        Text(
            text = when {
                state.offline -> stringResource(R.string.offline_title)
                n == 0 -> stringResource(R.string.signal_title_listening)
                else -> pluralStringResource(R.plurals.signal_title, n, n)
            },
            style = CastleThemeExt.style.screenTitle,
            color = c.text,
            modifier = Modifier.padding(top = 20.dp).semantics { heading() },
        )
    }
}

/**
 * The rings, the phone at their centre, a pulse spreading while Castle is looking, and a
 * dotted line from the phone to the selected TV. Decorative.
 */
@Composable
private fun SignalField(scanning: Boolean, selected: NodePos?, showRings: Boolean) {
    val c = CastleThemeExt.colors
    val reduced = CastleThemeExt.reducedMotion
    val transition = rememberInfiniteTransition(label = "signal")
    val pulse by transition.animateFloat(
        initialValue = 0f,
        targetValue = if (scanning && !reduced) 1f else 0f,
        animationSpec = infiniteRepeatable(tween(2600, easing = LinearEasing), RepeatMode.Restart),
        label = "pulse",
    )
    if (!showRings) return
    Box(Modifier.fillMaxSize().clearAndSetSemantics { }) {
        Canvas(Modifier.fillMaxSize()) {
            val cx = size.width / 2f
            val cy = size.height - 44.dp.toPx()
            val base = min(size.width, size.height * 1.15f)
            val center = Offset(cx, cy)
            val opacities = listOf(0.55f, 0.32f, 0.18f, 0.09f)
            RING_FRACTIONS.forEachIndexed { i, f ->
                drawCircle(c.primary.copy(alpha = opacities[i]), radius = base * f, center = center, style = Stroke(width = 1.5.dp.toPx()))
            }
            if (scanning && !reduced) {
                val r = 24.dp.toPx() + (base * 0.92f) * pulse
                drawCircle(c.primary.copy(alpha = (1f - pulse) * 0.6f), radius = r, center = center, style = Stroke(width = 2.dp.toPx()))
            }
            if (selected != null) {
                drawLine(
                    color = c.primary,
                    start = center,
                    end = Offset(selected.x.dp.toPx(), selected.y.dp.toPx()),
                    strokeWidth = 2.dp.toPx(),
                    cap = StrokeCap.Round,
                    pathEffect = PathEffect.dashPathEffect(floatArrayOf(2.dp.toPx(), 6.dp.toPx())),
                )
            }
        }
        // The phone.
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .padding(bottom = 20.dp)
                .size(48.dp)
                .clip(CircleShape)
                .background(c.text),
        ) {
            Icon(painterResource(R.drawable.ic_phone), contentDescription = null, tint = c.background, modifier = Modifier.size(20.dp))
        }
    }
}

/**
 * A TV on the rings, anchored at its circle's centre ([x], [y] in dp): the selected one large
 * and lit in the primary, others dark with their category colour, TVs that need setup dashed
 * and dimmed. Selecting is a radio choice for TalkBack.
 */
@Composable
private fun SignalNode(row: ReceiverRowUi, selected: Boolean, onSelect: () -> Unit, modifier: Modifier, x: Float, y: Float) {
    val c = CastleThemeExt.colors
    val circle by animateDpAsState(if (selected) 64.dp else 52.dp, label = "node")
    val description = rowDescription(row)
    val tint = row.kind.category().colors(c).content
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        modifier = modifier
            .offset(x = x.dp - 56.dp, y = y.dp - circle / 2)
            .width(112.dp)
            .alpha(if (row.usable || selected) 1f else 0.7f)
            .selectable(selected = selected, role = Role.RadioButton, onClick = onSelect)
            .clearAndSetSemantics {
                contentDescription = description
                role = Role.RadioButton
                this.selected = selected
                onClick { onSelect(); true }
            },
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .receiverSharedBounds(row.id)
                .then(
                    if (selected) Modifier.shadow(24.dp, CircleShape, ambientColor = c.primary, spotColor = c.primary) else Modifier,
                )
                .size(circle)
                .clip(CircleShape)
                .background(
                    when {
                        selected -> c.primary
                        row.usable -> c.surface2
                        else -> Color.Transparent
                    },
                )
                .then(
                    when {
                        selected -> Modifier.border(10.dp, c.primary.copy(alpha = 0.18f), CircleShape)
                        row.usable -> Modifier.border(1.dp, c.text.copy(alpha = 0.18f), CircleShape)
                        else -> Modifier
                    },
                ),
        ) {
            if (!selected && !row.usable) {
                Canvas(Modifier.fillMaxSize()) {
                    drawCircle(
                        c.text.copy(alpha = 0.4f),
                        radius = size.minDimension / 2f - 1.dp.toPx(),
                        style = Stroke(width = 1.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 4.dp.toPx()))),
                    )
                }
            }
            Icon(
                painterResource(kindIcon(row.kind)),
                contentDescription = null,
                tint = if (selected) c.onPrimary else if (row.usable) tint else c.text,
                modifier = Modifier.size(if (selected) 28.dp else 24.dp),
            )
        }
        Text(
            row.name,
            color = if (selected) c.text else c.textSecondary,
            fontSize = if (selected) 15.sp else 14.sp,
            fontWeight = if (selected) FontWeight(500) else FontWeight(400),
            textAlign = TextAlign.Center,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.padding(top = 8.dp),
        )
    }
}

/** TVs that didn't fit on the rings (or every TV on a very short screen), as a row of chips. */
@Composable
private fun SignalOverflow(all: List<ReceiverRowUi>, selectedId: String?, onSelect: (String) -> Unit) {
    if (all.isEmpty()) return
    LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp), contentPadding = PaddingValues(horizontal = 8.dp)) {
        items(all, key = { it.id }) { row ->
            CastleChip(row.name, selected = row.id == selectedId, onClick = { onSelect(row.id) })
        }
    }
}

/**
 * The inverse card at the bottom: the selected TV's kind and state, its name, and one button
 * (Cast, Pair, Open Castle; Open when it is playing). While looking, it says so.
 */
@Composable
private fun SignalBottomCard(selected: ReceiverRowUi?, state: HomeUiState, mode: HomeMode, actions: HomeActions) {
    val c = CastleThemeExt.colors
    val shape = RoundedCornerShape(CastleThemeExt.style.heroRadius)
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(c.inverseSurface)
            .padding(20.dp),
    ) {
        if (selected == null || mode == HomeMode.DISCOVERING) {
            Column(Modifier.weight(1f)) {
                Caption(stringResource(R.string.signal_listening_caption), color = c.inverseText.copy(alpha = 0.7f))
                Text(stringResource(R.string.home_scanning), color = c.inverseText, fontSize = 20.sp, fontWeight = FontWeight(500), modifier = Modifier.padding(top = 4.dp))
            }
            return@Row
        }
        val playing = selected.state == RowState.PLAYING
        Column(Modifier.weight(1f)) {
            Caption(
                if (playing && state.playingTitle != null) {
                    stringResource(R.string.home_now_showing, state.playingTitle)
                } else {
                    stringResource(R.string.home_hero_caption, stringResource(kindLabel(selected.kind)), rowStateText(selected.state))
                },
                color = c.inverseText.copy(alpha = 0.7f),
            )
            Text(
                selected.name, color = c.inverseText, fontSize = 20.sp, fontWeight = FontWeight(500),
                maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 4.dp),
            )
        }
        if (playing) {
            CastleButton(stringResource(R.string.home_open_now_playing), actions.onOpenNowPlaying, kind = ButtonKind.ON_INVERSE, height = 48.dp)
        } else {
            CastleButton(rowActionText(selected.state), { actions.onRow(selected) }, kind = ButtonKind.ON_INVERSE, height = 48.dp)
        }
    }
}
