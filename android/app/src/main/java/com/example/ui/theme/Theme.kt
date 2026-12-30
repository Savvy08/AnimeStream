package com.example.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import com.example.data.model.AppThemeMode
import com.example.data.model.WatchStatus

@Immutable
data class AnimeStreamColors(
    val isDark: Boolean,
    val canvas: Color,
    val sidebar: Color,
    val surface: Color,
    val surfaceElevated: Color,
    val input: Color,
    val border: Color,
    val borderHover: Color,
    val yummyAccent: Color,
    val completedCheck: Color,
    val textPrimary: Color,
    val textMuted: Color
) {
    fun statusColor(status: WatchStatus): Color = when (status) {
        WatchStatus.WATCHING -> AppPalette.StatusWatching
        WatchStatus.PLANNED -> AppPalette.StatusPlanned
        WatchStatus.ON_HOLD -> AppPalette.StatusOnHold
        WatchStatus.COMPLETED -> AppPalette.StatusCompleted
    }
}

private val DarkExtraColors = AnimeStreamColors(
    isDark = true,
    canvas = AppPalette.DarkCanvas,
    sidebar = AppPalette.DarkSidebar,
    surface = AppPalette.DarkSurface,
    surfaceElevated = AppPalette.DarkSurfaceElevated,
    input = AppPalette.DarkInput,
    border = AppPalette.DarkBorder,
    borderHover = AppPalette.DarkBorderHover,
    yummyAccent = AppPalette.YummyAccent,
    completedCheck = AppPalette.CompletedCheck,
    textPrimary = AppPalette.DarkOnSurface,
    textMuted = AppPalette.DarkOnSurfaceMuted
)

private val LightExtraColors = AnimeStreamColors(
    isDark = false,
    canvas = AppPalette.LightCanvas,
    sidebar = AppPalette.LightSidebar,
    surface = AppPalette.LightSurface,
    surfaceElevated = AppPalette.LightSurfaceElevated,
    input = AppPalette.LightInput,
    border = AppPalette.LightBorder,
    borderHover = AppPalette.LightBorderHover,
    yummyAccent = AppPalette.YummyAccent,
    completedCheck = AppPalette.CompletedCheck,
    textPrimary = AppPalette.LightOnSurface,
    textMuted = AppPalette.LightOnSurfaceMuted
)

private val DarkScheme = darkColorScheme(
    primary = AppPalette.PrimaryBlue,
    onPrimary = Color.White,
    primaryContainer = Color(0xFF1A2D4D),
    onPrimaryContainer = Color(0xFFD5E5FF),
    secondary = AppPalette.YummyAccent,
    onSecondary = Color.White,
    secondaryContainer = AppPalette.YummyAccentContainerDark,
    onSecondaryContainer = Color(0xFFFFD6E0),
    tertiary = AppPalette.StatusWatching,
    background = AppPalette.DarkCanvas,
    onBackground = AppPalette.DarkOnSurface,
    surface = AppPalette.DarkSurface,
    onSurface = AppPalette.DarkOnSurface,
    surfaceVariant = AppPalette.DarkSurfaceElevated,
    onSurfaceVariant = AppPalette.DarkOnSurfaceMuted,
    outline = AppPalette.DarkBorder,
    outlineVariant = AppPalette.DarkBorderHover,
    error = AppPalette.ErrorRed,
    onError = Color.White
)

private val LightScheme = lightColorScheme(
    primary = AppPalette.PrimaryBlueDark,
    onPrimary = Color.White,
    primaryContainer = Color(0xFFDCE8FD),
    onPrimaryContainer = Color(0xFF0E2A5E),
    secondary = AppPalette.YummyAccent,
    onSecondary = Color.White,
    secondaryContainer = AppPalette.YummyAccentContainerLight,
    onSecondaryContainer = Color(0xFF6B142C),
    tertiary = AppPalette.StatusWatching,
    background = AppPalette.LightCanvas,
    onBackground = AppPalette.LightOnSurface,
    surface = AppPalette.LightSurface,
    onSurface = AppPalette.LightOnSurface,
    surfaceVariant = AppPalette.LightSurfaceElevated,
    onSurfaceVariant = AppPalette.LightOnSurfaceMuted,
    outline = AppPalette.LightBorder,
    outlineVariant = AppPalette.LightBorderHover,
    error = AppPalette.ErrorRed,
    onError = Color.White
)

private val AppShapes = Shapes(
    extraSmall = RoundedCornerShape(6.dp),
    small = RoundedCornerShape(8.dp),
    medium = RoundedCornerShape(12.dp),
    large = RoundedCornerShape(16.dp),
    extraLarge = RoundedCornerShape(24.dp)
)

val LocalAnimeColors = staticCompositionLocalOf { DarkExtraColors }
val LocalAnimationsEnabled = staticCompositionLocalOf { true }

@Composable
fun AnimeStreamTheme(
    themeMode: AppThemeMode = AppThemeMode.DARK,
    animationsEnabled: Boolean = true,
    content: @Composable () -> Unit
) {
    val isDark = when (themeMode) {
        AppThemeMode.SYSTEM -> isSystemInDarkTheme()
        AppThemeMode.LIGHT -> false
        AppThemeMode.DARK -> true
    }
    val extraColors = if (isDark) DarkExtraColors else LightExtraColors
    val colorScheme = if (isDark) DarkScheme else LightScheme

    CompositionLocalProvider(
        LocalAnimeColors provides extraColors,
        LocalAnimationsEnabled provides animationsEnabled
    ) {
        MaterialTheme(
            colorScheme = colorScheme,
            typography = AppTypography,
            shapes = AppShapes,
            content = content
        )
    }
}
