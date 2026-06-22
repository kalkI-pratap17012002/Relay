package com.relay.android.feature.capture

import android.content.Intent
import androidx.lifecycle.ViewModel
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.StateFlow
import javax.inject.Inject

@HiltViewModel
class CaptureViewModel @Inject constructor(
    private val capture: MediaProjectionCapture
) : ViewModel() {
    val status: StateFlow<CaptureStatus> = capture.status

    /**
     * Delegates the Activity-result consent payload into the underlying capture pipeline.
     * Routed through the ViewModel (rather than injecting [MediaProjectionCapture] directly
     * into the Activity) to keep MainActivity's dependency surface consistent with how other
     * features (DeviceListViewModel, TransferViewModel) are the single entry point into their
     * respective feature modules.
     */
    fun startCapture(resultCode: Int, data: Intent, config: CaptureConfig) {
        capture.start(resultCode, data, config)
    }

    fun onPermissionDenied() = capture.onPermissionDenied()

    /**
     * Routes a post-rotation (or other display-metrics change) configuration into the capture
     * pipeline so the VirtualDisplay and the hardware encoder's input surface get reconfigured
     * instead of producing stretched/cropped frames at the stale dimensions captured at start().
     */
    fun onConfigurationChanged(config: CaptureConfig) = capture.onConfigurationChanged(config)

    fun stopCapture() = capture.stop()

    override fun onCleared() {
        capture.stop()
    }
}
