package com.relay.android.ui

import androidx.compose.material3.windowsizeclass.ExperimentalMaterial3WindowSizeClassApi
import androidx.compose.material3.windowsizeclass.WindowSizeClass
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

@OptIn(ExperimentalMaterial3WindowSizeClassApi::class)
class AdaptiveLayoutTest {

    @Test
    fun `compact width is not expanded`() {
        val sizeClass = WindowSizeClass.calculateFromSize(DpSize(360.dp, 800.dp))
        assertFalse(isExpandedLayout(sizeClass))
    }

    @Test
    fun `medium width is expanded`() {
        val sizeClass = WindowSizeClass.calculateFromSize(DpSize(700.dp, 800.dp))
        assertTrue(isExpandedLayout(sizeClass))
    }

    @Test
    fun `expanded width is expanded`() {
        val sizeClass = WindowSizeClass.calculateFromSize(DpSize(1200.dp, 800.dp))
        assertTrue(isExpandedLayout(sizeClass))
    }
}
