package com.aidenlive.castle.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp

/**
 * Maps the generated Castle tokens (CastleTokens.kt, ADR 0008) onto Material 3. Dynamic
 * colour is deliberately off: cobalt is Castle's brand primary on every surface.
 */
private fun scheme(c: CastleColorScheme, other: CastleColorScheme, dark: Boolean): ColorScheme {
    val base = if (dark) darkColorScheme() else lightColorScheme()
    return base.copy(
        primary = c.primary,
        onPrimary = c.onPrimary,
        primaryContainer = c.infoSurface,
        onPrimaryContainer = c.onSurface,
        inversePrimary = other.primary,
        secondary = c.onSurface2,
        onSecondary = c.surface,
        secondaryContainer = c.surface3,
        onSecondaryContainer = c.onSurface,
        tertiary = c.catCast,
        onTertiary = c.surface,
        tertiaryContainer = c.catCastSurface,
        onTertiaryContainer = c.onSurface,
        background = c.background,
        onBackground = c.onSurface,
        surface = c.surface,
        onSurface = c.onSurface,
        surfaceVariant = c.surface3,
        onSurfaceVariant = c.onSurface2,
        surfaceTint = c.primary,
        inverseSurface = c.inverseSurface,
        inverseOnSurface = c.onInverseSurface,
        error = c.error,
        onError = c.onError,
        errorContainer = c.errorSurface,
        onErrorContainer = c.onSurface,
        outline = c.outlineStrong,
        outlineVariant = c.outline,
        scrim = Color.Black,
        surfaceBright = c.surface,
        surfaceDim = c.surface3,
        surfaceContainerLowest = c.surface,
        surfaceContainerLow = c.surface2,
        surfaceContainer = c.surface2,
        surfaceContainerHigh = c.surface3,
        surfaceContainerHighest = c.outlineSoft,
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

private val shapes = Shapes(
    extraSmall = RoundedCornerShape(CastleRadius.xs),
    small = RoundedCornerShape(CastleRadius.sm),
    medium = RoundedCornerShape(CastleRadius.md),
    large = RoundedCornerShape(CastleRadius.lg),
    extraLarge = RoundedCornerShape(CastleRadius.xl),
)

/** Token colours Material 3 has no slot for: status and receiver-category colours. */
val LocalCastleColors = staticCompositionLocalOf { CastleColors.light }

@Composable
fun CastleTheme(dark: Boolean = isSystemInDarkTheme(), content: @Composable () -> Unit) {
    val c = if (dark) CastleColors.dark else CastleColors.light
    val other = if (dark) CastleColors.light else CastleColors.dark
    CompositionLocalProvider(LocalCastleColors provides c) {
        MaterialTheme(colorScheme = scheme(c, other, dark), typography = typography, shapes = shapes, content = content)
    }
}

object CastleThemeExt {
    val colors: CastleColorScheme
        @Composable get() = LocalCastleColors.current
}
