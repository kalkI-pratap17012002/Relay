package com.relay.android.feature.capture

sealed interface CaptureStatus {
    data object Idle : CaptureStatus
    data object PermissionDenied : CaptureStatus
    data class Capturing(
        val widthPx: Int,
        val heightPx: Int,
        val framesCaptured: Long,
        val startedAtMillis: Long
    ) : CaptureStatus
    data class Stopped(val totalFrames: Long, val durationMillis: Long) : CaptureStatus
    data class Error(val message: String) : CaptureStatus
}

data class CaptureConfig(
    val widthPx: Int,
    val heightPx: Int,
    val densityDpi: Int,
    val targetFps: Int = 30
)
