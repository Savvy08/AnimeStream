package com.example.ui.theme

import androidx.compose.ui.graphics.Color

// Exact palette tokens ported from Savvy08/AnimeStream AppPalette.swift
object AppPalette {
    // Dark theme
    val DarkCanvas = Color(0xFF111319)
    val DarkSidebar = Color(0xFF161920)
    val DarkSurface = Color(0xFF1D212A)
    val DarkSurfaceElevated = Color(0xFF252A36)
    val DarkInput = Color(0xFF191C24)
    val DarkBorder = Color(0x14FFFFFF)
    val DarkBorderHover = Color(0x2EFFFFFF)
    val DarkOnSurface = Color(0xFFF1F3F8)
    val DarkOnSurfaceMuted = Color(0xFF9AA3B5)

    // Light theme
    val LightCanvas = Color(0xFFF5F6FA)
    val LightSidebar = Color(0xFFEDEFF4)
    val LightSurface = Color(0xFFFFFFFF)
    val LightSurfaceElevated = Color(0xFFF9FAFD)
    val LightInput = Color(0xFFFFFFFF)
    val LightBorder = Color(0x14000000)
    val LightBorderHover = Color(0x2E000000)
    val LightOnSurface = Color(0xFF141821)
    val LightOnSurfaceMuted = Color(0xFF5D6678)

    // Brand & Accent colors
    val PrimaryBlue = Color(0xFF4F8DF5)
    val PrimaryBlueDark = Color(0xFF3B76E0)
    val YummyAccent = Color(0xFFE84D70)
    val YummyAccentContainerDark = Color(0xFF3B1A26)
    val YummyAccentContainerLight = Color(0xFFFCE7EC)
    val CompletedCheck = Color(0xFF29C76B)
    val ErrorRed = Color(0xFFEF5350)

    // Watch status semantic colors
    val StatusWatching = Color(0xFF29B861)
    val StatusPlanned = Color(0xFFEB8A24)
    val StatusOnHold = Color(0xFF995CE6)
    val StatusCompleted = Color(0xFF7A828F)
}
