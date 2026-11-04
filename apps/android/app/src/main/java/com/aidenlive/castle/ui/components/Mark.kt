package com.aidenlive.castle.ui.components

import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import com.aidenlive.castle.R
import com.aidenlive.castle.ui.theme.CastleThemeExt

/**
 * The Castle mark's geometry from packages/design/brand/README.md on its 32-unit grid: the
 * body, then the signal (two stroke-2.3 round-capped arcs and a dot) as outlines. Filled
 * evenOdd, the signal is a true knock-out on any background (mark-knockout.svg). The same
 * string is in res/drawable/ic_launcher_foreground.xml, ic_launcher_monochrome.xml and
 * ic_notification.xml.
 */
private const val MARK_BODY = "M3,5h6v4h4V5h6v4h4V5h6v20a2,2 0 0,1 -2,2H5a2,2 0 0,1 -2,-2z"
private const val MARK_SIGNAL =
    "M9.5,10.35A11.15,11.15 0 0,1 20.65,21.5A1.15,1.15 0 0,1 18.35,21.5A8.85,8.85 0 0,0 9.5,12.65A1.15,1.15 0 0,1 9.5,10.35Z " +
        "M9.5,15.35A6.15,6.15 0 0,1 15.65,21.5A1.15,1.15 0 0,1 13.35,21.5A3.85,3.85 0 0,0 9.5,17.65A1.15,1.15 0 0,1 9.5,15.35Z " +
        "M7.8,21.5A1.7,1.7 0 1,0 11.2,21.5A1.7,1.7 0 1,0 7.8,21.5Z"

/** The mark as a vector; built once. Tinted at draw time, so it follows the chosen primary. */
val CastleMarkVector: ImageVector by lazy {
    ImageVector.Builder(
        name = "CastleMark",
        defaultWidth = 32.dp,
        defaultHeight = 32.dp,
        viewportWidth = 32f,
        viewportHeight = 32f,
    ).addPath(
        pathData = addPathNodes("$MARK_BODY $MARK_SIGNAL"),
        pathFillType = PathFillType.EvenOdd,
        fill = SolidColor(Color.White),
    ).build()
}

/** The mark in [color] (the primary by default), [size] square. Decorative unless [contentDescription] is given. */
@Composable
fun CastleMark(modifier: Modifier = Modifier, size: Dp = 30.dp, color: Color = CastleThemeExt.colors.primary, contentDescription: String? = null) {
    Image(
        imageVector = CastleMarkVector,
        contentDescription = contentDescription,
        colorFilter = ColorFilter.tint(color),
        modifier = modifier.size(size),
    )
}

/** Mark and "Castle", as at the top of every Home. Read once as "Castle", a heading. */
@Composable
fun CastleWordmark(modifier: Modifier = Modifier, markSize: Dp = 30.dp) {
    val name = stringResource(R.string.app_name)
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        modifier = modifier.clearAndSetSemantics {
            contentDescription = name
            heading()
        },
    ) {
        CastleMark(size = markSize)
        Text(name, fontSize = 18.sp, fontWeight = FontWeight(500), letterSpacing = (-0.01).em, color = CastleThemeExt.colors.text)
    }
}
