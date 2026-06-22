package com.relay.android.feature.capture

import android.media.MediaFormat
import org.junit.Assert.assertEquals
import org.junit.Test

class EncoderConfigTest {

    @Test
    fun `forResolution at 720p returns 2 Mbps`() {
        val config = EncoderConfig.forResolution(1280, 720)
        assertEquals(2_000_000, config.bitrateBps)
    }

    @Test
    fun `forResolution at 1080p returns 4 Mbps`() {
        val config = EncoderConfig.forResolution(1920, 1080)
        assertEquals(4_000_000, config.bitrateBps)
    }

    @Test
    fun `forResolution above 1080p returns 6 Mbps`() {
        val config = EncoderConfig.forResolution(3840, 2160)
        assertEquals(6_000_000, config.bitrateBps)
    }

    @Test
    fun `forResolution preserves width and height`() {
        val config = EncoderConfig.forResolution(1920, 1080)
        assertEquals(1920, config.widthPx)
        assertEquals(1080, config.heightPx)
    }

    @Test
    fun `defaults are frameRate 30, iFrameInterval 2 seconds, AVC mime type`() {
        val config = EncoderConfig.forResolution(1280, 720)
        assertEquals(30, config.frameRate)
        assertEquals(2, config.iFrameIntervalSeconds)
        assertEquals(MediaFormat.MIMETYPE_VIDEO_AVC, config.mimeType)
    }

    @Test
    fun `explicit constructor allows overriding bitrate and defaults`() {
        val config = EncoderConfig(widthPx = 640, heightPx = 480, bitrateBps = 500_000)
        assertEquals(640, config.widthPx)
        assertEquals(480, config.heightPx)
        assertEquals(500_000, config.bitrateBps)
        assertEquals(30, config.frameRate)
        assertEquals(2, config.iFrameIntervalSeconds)
    }

    @Test
    fun `boundary at exactly 720p pixel count uses the 720p tier`() {
        // 1280x720 == 921_600 pixels, exactly at the <= boundary.
        val config = EncoderConfig.forResolution(1280, 720)
        assertEquals(2_000_000, config.bitrateBps)
    }

    @Test
    fun `boundary at exactly 1080p pixel count uses the 1080p tier`() {
        val config = EncoderConfig.forResolution(1920, 1080)
        assertEquals(4_000_000, config.bitrateBps)
    }

    @Test
    fun `one pixel above 1080p uses the higher-res tier`() {
        val config = EncoderConfig.forResolution(1921, 1080)
        assertEquals(6_000_000, config.bitrateBps)
    }
}
