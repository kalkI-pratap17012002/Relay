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
import kotlinx.coroutines.flow.update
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
    //
    // That same HandlerThread doubles as the single serialization point for every mutation of
    // mediaProjection/virtualDisplay/imageReader/frameCount/_status. start()/stop()/
    // onConfigurationChanged() are called from the main thread (via Activity/ViewModel), while
    // MediaProjection.Callback.onStop() fires on this handler's thread — without a single thread
    // owning all of these fields, concurrent calls can interleave (e.g. two onConfigurationChanged
    // calls racing, or stop() racing the system's onStop() callback) and corrupt state or
    // double-close/operate on already-released framework objects. Posting all actual mutation
    // logic onto captureHandler makes that interleaving impossible by construction.
    @Volatile private var handlerThread: HandlerThread? = null
    @Volatile private var captureHandler: Handler? = null

    /** Call from Activity.onActivityResult with the data Intent from the system consent dialog. */
    fun start(resultCode: Int, data: Intent, config: CaptureConfig) {
        // Bootstrap the handler thread synchronously if it doesn't exist yet. This is a one-time,
        // cheap setup step; it's safe to do on the calling thread because nothing else can be
        // racing it (no prior start() means no onStop()/onConfigurationChanged() in flight either).
        if (handlerThread == null) {
            val thread = HandlerThread("MediaProjectionCapture").apply { start() }
            handlerThread = thread
            captureHandler = Handler(thread.looper)
        }
        captureHandler?.post { startInternal(resultCode, data, config) }
    }

    /** Runs only on captureHandler's thread — see field doc above. */
    private fun startInternal(resultCode: Int, data: Intent, config: CaptureConfig) {
        if (mediaProjection != null) {
            Log.w(TAG, "start() called while already capturing — ignoring")
            return
        }
        try {
            val bgHandler = captureHandler ?: return
            // Reset before any listener can possibly fire, so a real frame count from this
            // session can never be clobbered by a reset ordered after registration.
            frameCount.set(0)

            val projection = projectionManager.getMediaProjection(resultCode, data)
            mediaProjection = projection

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
                    // instead of the stale snapshot captured at start(). update{} avoids a
                    // read-then-write race against any other thread mutating _status.
                    _status.update { current ->
                        if (current is CaptureStatus.Capturing) current.copy(framesCaptured = newCount)
                        else CaptureStatus.Capturing(widthPx, heightPx, newCount, startedAt)
                    }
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
            _status.value = CaptureStatus.Capturing(config.widthPx, config.heightPx, 0, startedAt)

            projection.registerCallback(object : MediaProjection.Callback() {
                override fun onStop() {
                    Log.i(TAG, "MediaProjection stopped by system")
                    // Already running on captureHandler's thread (we registered this callback
                    // with bgHandler below), so call stopInternal() directly rather than stop(),
                    // which would otherwise re-post and delay the cleanup by one more dispatch.
                    stopInternal()
                }
            }, bgHandler)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to start capture", e)
            _status.value = CaptureStatus.Error(e.message ?: "Unknown capture error")
            cleanupInternal()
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
        captureHandler?.post { onConfigurationChangedInternal(newConfig) }
    }

    /** Runs only on captureHandler's thread, serialized with startInternal/stopInternal/onStop. */
    private fun onConfigurationChangedInternal(newConfig: CaptureConfig) {
        val display = virtualDisplay ?: return
        val bgHandler = captureHandler ?: return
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
                _status.update { current ->
                    if (current is CaptureStatus.Capturing) current.copy(framesCaptured = newCount)
                    else CaptureStatus.Capturing(widthPx, heightPx, newCount, startedAt)
                }
            }
        }, bgHandler)

        // Swap the new reader in, repoint the VirtualDisplay's surface, then close the old
        // reader — in that order, so there's never a moment with no valid surface attached.
        imageReader = newReader
        display.resize(newConfig.widthPx, newConfig.heightPx, newConfig.densityDpi)
        display.surface = newReader.surface
        oldReader.close()

        // update{} instead of read-then-copy-then-assign: since the listener above (and any
        // in-flight frame callback from the previous reader) can mutate _status concurrently
        // from this same handler thread between dispatches, the atomic update avoids clobbering
        // a frame-count bump that lands between our read of `current` and our write.
        _status.update { current ->
            if (current is CaptureStatus.Capturing) {
                current.copy(widthPx = newConfig.widthPx, heightPx = newConfig.heightPx)
            } else {
                current
            }
        }
    }

    fun stop() {
        val existingHandler = captureHandler
        if (existingHandler == null) {
            // No session was ever started (no handler thread to post onto) — there's nothing to
            // tear down, but callers (including the existing test suite) still expect stop() to
            // publish a Stopped transition so the UI doesn't hang waiting on a status change.
            stopInternal()
            return
        }
        existingHandler.post { stopInternal() }
    }

    /** Runs only on captureHandler's thread (or is a no-op if no session was ever started). */
    private fun stopInternal() {
        val total = frameCount.get()
        val duration = if (startedAt > 0) System.currentTimeMillis() - startedAt else 0
        cleanupInternal()
        _status.value = CaptureStatus.Stopped(total, duration)
    }

    fun onPermissionDenied() {
        _status.value = CaptureStatus.PermissionDenied
    }

    fun currentFrameCount(): Long = frameCount.get()

    /** Runs only on captureHandler's thread. */
    private fun cleanupInternal() {
        virtualDisplay?.release()
        virtualDisplay = null
        imageReader?.close()
        imageReader = null
        mediaProjection?.stop()
        mediaProjection = null
        // Quit and drop the handler thread; start()'s bootstrap check will create a fresh one
        // for the next session. We can't call Looper.quitSafely() and then keep posting from
        // within this same dispatch, but cleanupInternal() is always the last thing a given
        // dispatch does, so this is safe.
        captureHandler = null
        handlerThread?.quitSafely()
        handlerThread = null
    }
}
