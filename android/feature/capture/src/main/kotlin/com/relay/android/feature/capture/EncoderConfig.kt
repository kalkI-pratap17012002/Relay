package com.relay.android.feature.capture

/**
 * Tuning profile for [HardwareEncoder]. Resolution is required (it determines the encoder's
 * input surface size, which must match the [android.hardware.display.VirtualDisplay] exactly);
 * bitrate defaults to a conservative tier via [forResolution] but can be overridden directly.
 */
data class EncoderConfig(
    val widthPx: Int,
    val heightPx: Int,
    val bitrateBps: Int,
    val frameRate: Int = 30,
    val iFrameIntervalSeconds: Int = 2,
    val mimeType: String = android.media.MediaFormat.MIMETYPE_VIDEO_AVC
) {
    companion object {
        /** Conservative bitrate tiers based on resolution, tuned for low-latency local-network casting. */
        fun forResolution(widthPx: Int, heightPx: Int): EncoderConfig {
            val pixelCount = widthPx.toLong() * heightPx.toLong()
            val bitrate = when {
                pixelCount <= 1280L * 720L -> 2_000_000   // 720p tier: 2 Mbps
                pixelCount <= 1920L * 1080L -> 4_000_000  // 1080p tier: 4 Mbps
                else -> 6_000_000                          // higher-res tier: 6 Mbps
            }
            return EncoderConfig(widthPx, heightPx, bitrate)
        }
    }
}
