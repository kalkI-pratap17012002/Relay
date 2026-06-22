package com.relay.android.ui

import androidx.compose.material3.windowsizeclass.ExperimentalMaterial3WindowSizeClassApi
import androidx.compose.material3.windowsizeclass.WindowSizeClass
import androidx.compose.material3.windowsizeclass.WindowWidthSizeClass

/**
 * True on Medium/Expanded width windows (tablets, foldables unfolded, large-screen split view),
 * false on Compact width (phones). MainActivity uses this to switch between a two-pane
 * device-list + detail layout and the existing single-pane Screen-switcher.
 */
@OptIn(ExperimentalMaterial3WindowSizeClassApi::class)
fun isExpandedLayout(windowSizeClass: WindowSizeClass): Boolean =
    windowSizeClass.widthSizeClass != WindowWidthSizeClass.Compact
