package com.relay.android.ui.theme

import android.os.Build
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalContext

/**
 * App-wide Material You theme. Uses the device's dynamic, wallpaper-derived color scheme on
 * API 31+ (Android 12+) when [dynamicColor] is true, and falls back to the static Relay brand
 * palette ([RelayPrimaryLight]/[RelayPrimaryDark]) on older devices or when dynamic color is
 * disabled. Replaces the bare `MaterialTheme { ... }` wrapper MainActivity used through Phase 8.
 */
@Composable
fun RelayTheme(
    darkTheme: Boolean = isSystemInDarkTheme(),
    dynamicColor: Boolean = true,
    content: @Composable () -> Unit
) {
    val colorScheme = when {
        dynamicColor && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S -> {
            val context = LocalContext.current
            if (darkTheme) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context)
        }
        darkTheme -> darkColorScheme(primary = RelayPrimaryDark, onPrimary = RelayOnPrimaryDark)
        else -> lightColorScheme(primary = RelayPrimaryLight, onPrimary = RelayOnPrimaryLight)
    }
    MaterialTheme(colorScheme = colorScheme, typography = RelayTypography, content = content)
}
