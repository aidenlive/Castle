package com.aidenlive.castle.ui.theme

import android.provider.Settings
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import com.aidenlive.castle.data.settings.Look

/**
 * Maps the generated Castle tokens (CastleTokens.kt, ADR 0012) onto Material 3 and adds what
 * Material has no slot for: the active [Look], its [LookStyle], status/category colours and
 * the reduced-motion flag. Dynamic colour is deliberately off: the primary is the person's
 * chosen family (pink by default).
 */
private fun scheme(c: CastleColorScheme, dark: Boolean): ColorScheme {
    val base = if (dark) darkColorScheme() else lightColorScheme()
    return base.copy(
        primary = c.primary,
        onPrimary = c.onPrimary,
        primaryContainer = c.primarySoft,
        onPrimaryContainer = c.text,
        inversePrimary = c.primaryText,
        secondary = c.textSecondary,
        onSecondary = c.surface,
        secondaryContainer = c.surface3,
        onSecondaryContainer = c.text,
        tertiary = c.catCast,
        onTertiary = c.surface,
        tertiaryContainer = c.catCastSurface,
        onTertiaryContainer = c.text,
        background = c.background,
        onBackground = c.text,
        surface = c.surface,
        onSurface = c.text,
        surfaceVariant = c.surface2,
        onSurfaceVariant = c.textMuted,
        surfaceTint = Color.Transparent,
        inverseSurface = c.inverseSurface,
        inverseOnSurface = c.inverseText,
        error = c.error,
        onError = c.onError,
        errorContainer = c.errorSurface,
        onErrorContainer = c.errorText,
        outline = c.borderStrong,
        outlineVariant = c.outlineSoft,
        scrim = Color.Black,
        surfaceBright = c.surface,
        surfaceDim = c.background,
        surfaceContainerLowest = c.background,
        surfaceContainerLow = c.surface,
        surfaceContainer = c.surface,
        surfaceContainerHigh = c.surface2,
        surfaceContainerHighest = c.surface3,
    )
}

private fun CastleTypeToken.style() = TextStyle(
    fontFamily = if (mono) FontFamily.Monospace else FontFamily.Default,
    fontWeight = weight,
    fontSize = size,
    lineHeight = (size.value * lineHeight).sp,
    letterSpacing = trackingEm.em,
)

private val typography = Typography(
    displayLarge = CastleType.headlineDisplay.style(),
    displayMedium = CastleType.headlineLg.style(),
    displaySmall = CastleType.headlineMd.style(),
    headlineLarge = CastleType.headlineMd.style(),
    headlineMedium = CastleType.headlineSm.style(),
    headlineSmall = CastleType.headlineXs.style(),
    titleLarge = CastleType.headlineSm.style(),
    titleMedium = CastleType.headlineXs.style(),
    titleSmall = CastleType.labelLg.style(),
    bodyLarge = CastleType.bodyMd.style(),
    bodyMedium = CastleType.bodySm.style(),
    bodySmall = CastleType.bodyXs.style(),
    labelLarge = CastleType.labelLg.style(),
    labelMedium = CastleType.labelMd.style(),
    labelSmall = CastleType.captionMd.style(),
)

/**
 * What changes from look to look outside the signature screens: corner radii, the big
 * screen-title style and how controls are drawn. Screens read it through [LocalLookStyle].
 */
@Immutable
data class LookStyle(
    val look: Look,
    val dark: Boolean,
    /** Tiles, notices, list cards. */
    val cardRadius: Dp,
    /** Cinema's hero card, artwork, sheets. */
    val heroRadius: Dp,
    /** PIN cells, swatch tiles, small framed things. */
    val tileRadius: Dp,
    /** Category badges and number cells. */
    val badgeRadius: Dp,
    /** The large title at the top of a screen ("Choose a screen", "Screens"). */
    val screenTitle: TextStyle,
    /** A sheet's or section's title. */
    val sheetTitle: TextStyle,
    /** Small mono capitals ("NOW SHOWING · …"); set the text in upper case. */
    val caption: TextStyle,
    /** Gallery separates rows with hairlines instead of cards. */
    val hairlines: Boolean,
    /** Signal draws secondary controls as outlines; Cinema as glass fills; Gallery as white fills with a border. */
    val controls: ControlStyle,
)

enum class ControlStyle { GLASS, OUTLINE, FRAMED }

private val monoCaption = TextStyle(
    fontFamily = FontFamily.Monospace,
    fontWeight = FontWeight(500),
    fontSize = 11.sp,
    lineHeight = 15.sp,
    letterSpacing = 0.08.em,
)

private fun lookStyle(look: Look, dark: Boolean): LookStyle = when (look) {
    Look.CINEMA -> LookStyle(
        look = look, dark = dark,
        cardRadius = 24.dp, heroRadius = 28.dp, tileRadius = CastleRadius.md, badgeRadius = 12.dp,
        screenTitle = TextStyle(fontWeight = FontWeight(500), fontSize = 40.sp, lineHeight = 42.sp, letterSpacing = (-0.03).em),
        sheetTitle = TextStyle(fontWeight = FontWeight(500), fontSize = 26.sp, lineHeight = 30.sp, letterSpacing = (-0.02).em),
        caption = monoCaption,
        hairlines = false,
        controls = ControlStyle.GLASS,
    )
    Look.SIGNAL -> LookStyle(
        look = look, dark = dark,
        cardRadius = 24.dp, heroRadius = 28.dp, tileRadius = CastleRadius.md, badgeRadius = 12.dp,
        screenTitle = TextStyle(fontWeight = FontWeight(500), fontSize = 34.sp, lineHeight = 38.sp, letterSpacing = (-0.025).em),
        sheetTitle = TextStyle(fontWeight = FontWeight(500), fontSize = 26.sp, lineHeight = 30.sp, letterSpacing = (-0.02).em),
        caption = monoCaption,
        hairlines = false,
        controls = ControlStyle.OUTLINE,
    )
    Look.GALLERY -> LookStyle(
        look = look, dark = dark,
        cardRadius = CastleRadius.sm, heroRadius = CastleRadius.md, tileRadius = CastleRadius.xs, badgeRadius = CastleRadius.xs,
        screenTitle = TextStyle(fontWeight = FontWeight(500), fontSize = 64.sp, lineHeight = 61.sp, letterSpacing = (-0.04).em),
        sheetTitle = TextStyle(fontWeight = FontWeight(500), fontSize = 32.sp, lineHeight = 34.sp, letterSpacing = (-0.03).em),
        caption = monoCaption,
        hairlines = true,
        controls = ControlStyle.FRAMED,
    )
}

private fun shapesFor(s: LookStyle) = Shapes(
    extraSmall = RoundedCornerShape(s.badgeRadius),
    small = RoundedCornerShape(s.tileRadius),
    medium = RoundedCornerShape(s.cardRadius),
    large = RoundedCornerShape(s.heroRadius),
    extraLarge = RoundedCornerShape(s.heroRadius + 4.dp),
)

/** Token colours Material 3 has no slot for: status and receiver-category colours. */
val LocalCastleColors = staticCompositionLocalOf { CastleColors.dark }

/** The active look (ADR 0013). */
val LocalLook = staticCompositionLocalOf { Look.CINEMA }

/** The active look's component styling. */
val LocalLookStyle = staticCompositionLocalOf { lookStyle(Look.CINEMA, dark = true) }

/** True when the system's animator duration scale is 0: every motion becomes a cross-fade. */
val LocalReducedMotion = staticCompositionLocalOf { false }

/** Whether [look] is drawn dark: Cinema and Signal always; Gallery follows the system. */
@Composable
fun isLookDark(look: Look): Boolean = when (look) {
    Look.GALLERY -> isSystemInDarkTheme()
    Look.CINEMA, Look.SIGNAL -> true
}

/** The colour scheme for a theme and primary family, falling back to pink for an unknown family. */
fun castleColors(dark: Boolean, primary: String): CastleColorScheme {
    val base = if (dark) CastleColors.dark else CastleColors.light
    val options = if (dark) CastlePrimaryOptions.dark else CastlePrimaryOptions.light
    val p = options[primary] ?: options[CastlePrimaryOptions.DEFAULT]
    return if (p != null) base.withPrimary(p) else base
}

/**
 * Castle's theme. [look] and [primary] come from the person's appearance (Settings ›
 * Appearance); [dark] overrides the look's own rule (tests and previews only).
 */
@Composable
fun CastleTheme(
    look: Look = Look.CINEMA,
    primary: String = CastlePrimaryOptions.DEFAULT,
    dark: Boolean? = null,
    content: @Composable () -> Unit,
) {
    val isDark = dark ?: isLookDark(look)
    val c = remember(isDark, primary) { castleColors(isDark, primary) }
    val style = remember(look, isDark) { lookStyle(look, isDark) }
    val context = LocalContext.current
    val reducedMotion = remember(context) {
        Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
    }
    CompositionLocalProvider(
        LocalCastleColors provides c,
        LocalLook provides look,
        LocalLookStyle provides style,
        LocalReducedMotion provides reducedMotion,
    ) {
        MaterialTheme(colorScheme = scheme(c, isDark), typography = typography, shapes = shapesFor(style)) {
            CompositionLocalProvider(LocalContentColor provides c.text, content = content)
        }
    }
}

object CastleThemeExt {
    val colors: CastleColorScheme
        @Composable get() = LocalCastleColors.current

    val look: Look
        @Composable get() = LocalLook.current

    val style: LookStyle
        @Composable get() = LocalLookStyle.current

    val reducedMotion: Boolean
        @Composable get() = LocalReducedMotion.current
}
