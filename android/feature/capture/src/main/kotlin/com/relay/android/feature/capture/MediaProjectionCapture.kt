package com.relay.android.feature.capture

import android.content.Intent
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Handler
import android.os.HandlerThread
import android.util.Log
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.concurrent.atomic.AtomicLong
import javax.inject.Inject
import javax.inject.Singleton

private const val TAG = "MediaProjectionCapture"
private const val VIRTUAL_DISPLAY_NAME = "RelayCapture"
private const val IMAGE_READER_MAX_IMAGES = 2

/**
 * Wraps the MediaProjection -> VirtualDisplay -> ImageReader pipeline that turns a user-granted
 * screen-capture consent into a stream of frames landing on a Surface. This phase does not
 * encode those frames (no MediaCodec yet) — it only proves frames are actually arriving by
 * counting them and republishing that count via [status] so callers (e.g. a future encoder
 * stage, or this phase's UI) can observe a live, non-stale frame rate.
 */
@Singleton
class MediaProjectionCapture @Inject constructor(
    private val projectionManager: MediaProjectionManager
) {
    private val _status = MutableStateFlow<CaptureStatus>(CaptureStatus.Idle)
    val status: StateFlow<CaptureStatus> = _status.asStateFlow()

    private var mediaProjection: MediaProjection? = null
    private var virtualDisplay: VirtualDisplay? = null
    private var imageReader: ImageReader? = null
    private val frameCount = AtomicLong(0)
    private var startedAt = 0L
    private var widthPx = 0
    private var heightPx = 0

    // ImageReader.OnImageAvailableListener fires on whatever Handler we give it. Passing `null`
    // defaults to the *calling thread's* Looper — start() is normally called from the Activity's
    // result callback on the main thread, so `null` would silently bind frame delivery to the
    // main Looper and risk jank/ANR-prone work piling up there. We don't want a literal
    // Handler(Looper.getMainLooper()) either, since acquiring/releasing images should not
    // compete with UI work. Instead we run a dedicated background HandlerThread so frame
    // bookkeeping never blocks (or is blocked by) the UI thread.
    private var handlerThread: HandlerThread? = null
    private var handler: Handler? = null

    /** Call from Activity.onActivityResult with the data Intent from the system consent dialog. */
    fun start(resultCode: Int, data: Intent, config: CaptureConfig) {
        if (mediaProjection != null) {
            Log.w(TAG, "start() called while already capturing — ignoring")
            return
        }
        try {
            val projection = projectionManager.getMediaProjection(resultCode, data)
            mediaProjection = projection

            val thread = HandlerThread("MediaProjectionCapture-ImageReader").apply { start() }
            handlerThread = thread
            val bgHandler = Handler(thread.looper)
            handler = bgHandler

            val reader = ImageReader.newInstance(
                config.widthPx, config.heightPx, PixelFormat.RGBA_8888, IMAGE_READER_MAX_IMAGES
            )
            imageReader = reader
            widthPx = config.widthPx
            heightPx = config.heightPx

            reader.setOnImageAvailableListener({ r ->
                r.acquireLatestImage()?.use { _ ->
                    val newCount = frameCount.incrementAndGet()
                    // Republish a fresh Capturing value so observers see a live frame count
                    // instead of the stale snapshot captured at start().
                    _status.value = CaptureStatus.Capturing(widthPx, heightPx, newCount, startedAt)
                }
            }, bgHandler)

            val display = projection.createVirtualDisplay(
                VIRTUAL_DISPLAY_NAME,
                config.widthPx, config.heightPx, config.densityDpi,
                DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
                reader.surface, null, bgHandler
            )
            virtualDisplay = display
            startedAt = System.currentTimeMillis()
            frameCount.set(0)
            _status.value = CaptureStatus.Capturing(config.widthPx, config.heightPx, 0, startedAt)

            projection.registerCallback(object : MediaProjection.Callback() {
                override fun onStop() {
                    Log.i(TAG, "MediaProjection stopped by system")
                    stop()
                }
            }, bgHandler)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to start capture", e)
            _status.value = CaptureStatus.Error(e.message ?: "Unknown capture error")
            cleanup()
        }
    }

    /**
     * Call when the screen rotates (or any display-metrics change occurs) while a capture is
     * active. [VirtualDisplay.resize] updates the display's logical size/density in place, but
     * the [ImageReader]'s backing [android.view.Surface] has a fixed buffer size that does NOT
     * automatically follow — so we must build a new ImageReader at the new dimensions and
     * re-point the VirtualDisplay's surface at it. The MediaProjection token itself is left
     * untouched: consent remains valid across rotation, and we deliberately avoid tearing down
     * and recreating the whole pipeline (which would risk a visible gap or a second consent
     * prompt). No-ops if capture isn't currently active.
     */
    fun onConfigurationChanged(newConfig: CaptureConfig) {
        val display = virtualDisplay ?: return
        val bgHandler = handler ?: return
        val oldReader = imageReader ?: return

        Log.i(TAG, "Reconfiguring capture for new dimensions ${newConfig.widthPx}x${newConfig.heightPx}")

        val newReader = ImageReader.newInstance(
            newConfig.widthPx, newConfig.heightPx, PixelFormat.RGBA_8888, IMAGE_READER_MAX_IMAGES
        )
        widthPx = newConfig.widthPx
        heightPx = newConfig.heightPx

        newReader.setOnImageAvailableListener({ r ->
            r.acquireLatestImage()?.use { _ ->
                val newCount = frameCount.incrementAndGet()
                _status.value = CaptureStatus.Capturing(widthPx, heightPx, newCount, startedAt)
            }
        }, bgHandler)

        // Swap the new reader in, repoint the VirtualDisplay's surface, then close the old
        // reader — in that order, so there's never a moment with no valid surface attached.
        imageReader = newReader
        display.resize(newConfig.widthPx, newConfig.heightPx, newConfig.densityDpi)
        display.surface = newReader.surface
        oldReader.close()

        val current = _status.value
        if (current is CaptureStatus.Capturing) {
            _status.value = current.copy(widthPx = newConfig.widthPx, heightPx = newConfig.heightPx)
        }
    }

    fun stop() {
        val total = frameCount.get()
        val duration = if (startedAt > 0) System.currentTimeMillis() - startedAt else 0
        cleanup()
        _status.value = CaptureStatus.Stopped(total, duration)
    }

    fun onPermissionDenied() {
        _status.value = CaptureStatus.PermissionDenied
    }

    fun currentFrameCount(): Long = frameCount.get()

    private fun cleanup() {
        virtualDisplay?.release()
        virtualDisplay = null
        imageReader?.close()
        imageReader = null
        mediaProjection?.stop()
        mediaProjection = null
        handlerThread?.quitSafely()
        handlerThread = null
        handler = null
    }
}
