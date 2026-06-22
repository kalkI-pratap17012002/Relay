package com.relay.android.feature.capture

import org.junit.Assert.assertEquals
import org.junit.Test

class CaptureStatusTest {

    @Test
    fun `CaptureConfig default targetFps is 30`() {
        val config = CaptureConfig(widthPx = 1080, heightPx = 1920, densityDpi = 420)
        assertEquals(30, config.targetFps)
    }

    @Test
    fun `CaptureConfig honors explicit targetFps`() {
        val config = CaptureConfig(widthPx = 1080, heightPx = 1920, densityDpi = 420, targetFps = 60)
        assertEquals(60, config.targetFps)
    }

    @Test
    fun `Idle and PermissionDenied are singletons that equal themselves`() {
        val idleA: CaptureStatus = CaptureStatus.Idle
        val idleB: CaptureStatus = CaptureStatus.Idle
        val deniedA: CaptureStatus = CaptureStatus.PermissionDenied
        val deniedB: CaptureStatus = CaptureStatus.PermissionDenied
        assertEquals(idleA, idleB)
        assertEquals(deniedA, deniedB)
    }

    @Test
    fun `Capturing holds its data and supports equality`() {
        val a = CaptureStatus.Capturing(widthPx = 1080, heightPx = 1920, framesCaptured = 42L, startedAtMillis = 1000L)
        val b = CaptureStatus.Capturing(widthPx = 1080, heightPx = 1920, framesCaptured = 42L, startedAtMillis = 1000L)
        assertEquals(a, b)
        assertEquals(1080, a.widthPx)
        assertEquals(1920, a.heightPx)
        assertEquals(42L, a.framesCaptured)
        assertEquals(1000L, a.startedAtMillis)
    }

    @Test
    fun `Stopped holds its data and supports equality`() {
        val a = CaptureStatus.Stopped(totalFrames = 900L, durationMillis = 30_000L)
        val b = CaptureStatus.Stopped(totalFrames = 900L, durationMillis = 30_000L)
        assertEquals(a, b)
        assertEquals(900L, a.totalFrames)
        assertEquals(30_000L, a.durationMillis)
    }

    @Test
    fun `Error holds its message and supports equality`() {
        val a = CaptureStatus.Error("boom")
        val b = CaptureStatus.Error("boom")
        assertEquals(a, b)
        assertEquals("boom", a.message)
    }
}
