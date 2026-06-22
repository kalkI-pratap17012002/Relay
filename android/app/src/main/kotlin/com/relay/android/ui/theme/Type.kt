package com.relay.android.ui.theme

import androidx.compose.material3.Typography

// Material3's default Typography() is a reasonable baseline — this app has no custom fonts to
// wire up, and prior phases used MaterialTheme's defaults throughout, so this preserves visual
// continuity while giving RelayTheme (Theme.kt) an explicit typography value to pass.
val RelayTypography = Typography()
