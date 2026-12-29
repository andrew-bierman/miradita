package com.miradita.companion.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import com.miradita.companion.contract.DashboardAppearance

private val MidnightBackground = Color(0xFF0A0F1A)
private val MidnightSurface = Color(0xFF131B2E)
private val SlateBackground = Color(0xFF141923)
private val SlateSurface = Color(0xFF1E2635)

private val AccentBlue = Color(0xFF4C8DFF)
private val AccentTeal = Color(0xFF2DD4BF)
private val AccentPurple = Color(0xFFA78BFA)

@Composable
fun MiraditaTheme(
    appearance: DashboardAppearance = DashboardAppearance.STANDARD,
    content: @Composable () -> Unit,
) {
    val dark = when (appearance.background) {
        DashboardAppearance.Background.SYSTEM -> isSystemInDarkTheme()
        DashboardAppearance.Background.MIDNIGHT,
        DashboardAppearance.Background.SLATE -> true
    }

    val primary = when (appearance.accent) {
        DashboardAppearance.Accent.SYSTEM,
        DashboardAppearance.Accent.BLUE -> AccentBlue
        DashboardAppearance.Accent.TEAL -> AccentTeal
        DashboardAppearance.Accent.PURPLE -> AccentPurple
    }

    val colorScheme = if (dark) {
        val bg = when (appearance.background) {
            DashboardAppearance.Background.MIDNIGHT -> MidnightBackground
            DashboardAppearance.Background.SLATE -> SlateBackground
            DashboardAppearance.Background.SYSTEM -> Color(0xFF0F141D)
        }
        val surface = when (appearance.background) {
            DashboardAppearance.Background.MIDNIGHT -> MidnightSurface
            DashboardAppearance.Background.SLATE -> SlateSurface
            DashboardAppearance.Background.SYSTEM -> Color(0xFF18202C)
        }
        darkColorScheme(
            primary = primary,
            secondary = AccentTeal,
            background = bg,
            surface = surface,
            surfaceVariant = surface.copy(alpha = 0.85f),
            onBackground = Color(0xFFF1F5F9),
            onSurface = Color(0xFFF1F5F9),
            onSurfaceVariant = Color(0xFF94A3B8),
        )
    } else {
        lightColorScheme(
            primary = primary,
            secondary = AccentTeal,
            background = Color(0xFFF8FAFC),
            surface = Color(0xFFFFFFFF),
            surfaceVariant = Color(0xFFE2E8F0),
            onBackground = Color(0xFF0F172A),
            onSurface = Color(0xFF0F172A),
            onSurfaceVariant = Color(0xFF475569),
        )
    }

    MaterialTheme(
        colorScheme = colorScheme,
        content = content,
    )
}
