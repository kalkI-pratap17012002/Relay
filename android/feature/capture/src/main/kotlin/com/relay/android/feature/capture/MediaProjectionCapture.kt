package com.relay.android.feature.capture

import android.content.Intent
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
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

/**
 * Wraps the MediaProjection -> VirtualDisplay -> MediaCodec pipeline that turns a user-granted
 * screen-capture consent into a stream of hardware-encoded frames. The VirtualDisplay renders
 * directly into the [HardwareEncoder]'s input surface (MediaCodec.createInputSurface()) for a
 * zero-copy path — there is no intermediate ImageReader. Encoded-frame arrival (via
 * HardwareEncoder.onEncodedFrame) is the "proof of life" signal, replacing Phase 5's
 * ImageReader-based frame counter; [CaptureStatus.Capturing.framesCaptured] now means "frames
 * encoded" rather than "frames rendered by the compositor", but is otherwise the same field.
 */
@Singleton
class MediaProjectionCapture @Inject constructor(
    private val projectionManager: MediaProjectionManager,
    private val hardwareEncoder: HardwareEncoder
) {
    private val _status = MutableStateFlow<CaptureStatus>(CaptureStatus.Idle)
    val status: StateFlow<CaptureStatus> = _status.asStateFlow()

    private var mediaProjection: MediaProjection? = null
    private var virtualDisplay: VirtualDisplay? = null
    private val frameCount = AtomicLong(0)
    private var startedAt = 0L
    private var widthPx = 0
    private var heightPx = 0

    // HardwareEncoder.onEncodedFrame fires on HardwareEncoder's own dedicated output-reading
    // thread (see HardwareEncoder's class doc — it blocks on dequeueOutputBuffer with a timeout
    // and therefore can't run on captureHandler without stalling every other posted mutation for
    // up to that timeout each iteration). To keep every mutation of mediaProjection/
    // virtualDisplay/frameCount/_status serialized on a single thread (the same discipline
    // hardened in Phase 5), the callback below does no mutation itself — it just re-posts onto
    // captureHandler.
    //
    // That same HandlerThread doubles as the single serialization point for every mutation of
    // mediaProjection/virtualDisplay/frameCount/_status. start()/stop()/onConfigurationChanged()
    // are called from the main thread (via Activity/ViewModel), while MediaProjection.Callback.
    // onStop() fires on this handler's thread — without a single thread owning all of these
    // fields, concurrent calls can interleave (e.g. two onConfigurationChanged calls racing, or
    // stop() racing the system's onStop() callback) and corrupt state or double-close/operate on
    // already-released framework objects. Posting all actual mutation logic onto captureHandler
    // makes that interleaving impossible by construction.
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

            widthPx = config.widthPx
            heightPx = config.heightPx

            // onEncodedFrame fires on HardwareEncoder's own output thread — re-post the actual
            // mutation onto captureHandler so frameCount/_status stay serialized with every other
            // mutation of capture state (see field doc above).
            hardwareEncoder.onEncodedFrame = { _ ->
                bgHandler.post { onEncodedFrameInternal() }
            }
            hardwareEncoder.onError = { e ->
                bgHandler.post {
                    Log.e(TAG, "Hardware encoder reported an error", e)
                    _status.value = CaptureStatus.Error(e.message ?: "Encoder error")
                    cleanupInternal()
                }
            }
            val encoderSurface = hardwareEncoder.createInputSurface(
                EncoderConfig.forResolution(config.widthPx, config.heightPx)
            )

            val display = projection.createVirtualDisplay(
                VIRTUAL_DISPLAY_NAME,
                config.widthPx, config.heightPx, config.densityDpi,
                DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
                encoderSurface, null, bgHandler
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

    /** Runs only on captureHandler's thread — invoked (via re-post) for every encoded frame. */
    private fun onEncodedFrameInternal() {
        val newCount = frameCount.incrementAndGet()
        // Republish a fresh Capturing value so observers see a live frame count instead of the
        // stale snapshot captured at start(). update{} avoids a read-then-write race against any
        // other thread mutating _status — though since this now always runs on captureHandler,
        // that race is structurally impossible; update{} is kept for defense-in-depth and
        // consistency with onConfigurationChangedInternal below.
        _status.update { current ->
            if (current is CaptureStatus.Capturing) current.copy(framesCaptured = newCount)
            else CaptureStatus.Capturing(widthPx, heightPx, newCount, startedAt)
        }
    }

    /**
     * Call when the screen rotates (or any display-metrics change occurs) while a capture is
     * active. [VirtualDisplay.resize] updates the display's logical size/density in place, but
     * the encoder's input surface has a FIXED size tied to the [android.media.MediaFormat] used
     * at MediaCodec.configure() time — it does NOT automatically follow a resize. So a real
     * resolution change requires stopping and recreating the [HardwareEncoder] to get a new,
     * correctly-sized input surface, then re-pointing the VirtualDisplay at it (in addition to,
     * not instead of, calling resize() for the logical display size/density). The MediaProjection
     * token itself is left untouched: consent remains valid across rotation, and we deliberately
     * avoid tearing down and recreating the whole pipeline (which would risk a visible gap or a
     * second consent prompt). No-ops if capture isn't currently active.
     */
    fun onConfigurationChanged(newConfig: CaptureConfig) {
        captureHandler?.post { onConfigurationChangedInternal(newConfig) }
    }

    /** Runs only on captureHandler's thread, serialized with startInternal/stopInternal/onStop. */
    private fun onConfigurationChangedInternal(newConfig: CaptureConfig) {
        val display = virtualDisplay ?: return
        val bgHandler = captureHandler ?: return

        Log.i(TAG, "Reconfiguring capture for new dimensions ${newConfig.widthPx}x${newConfig.heightPx}")

        // Stop the old encoder (joins its output thread, releases the codec) before creating a
        // new one — createInputSurface() internally does `codec = mc`, so the old codec reference
        // must already be torn down to avoid leaking it or racing its output thread against the
        // new one.
        hardwareEncoder.stop()

        widthPx = newConfig.widthPx
        heightPx = newConfig.heightPx

        // Re-arm callbacks: stop() does not clear onEncodedFrame/onError, but re-assigning here
        // keeps this method self-contained and makes the re-arm explicit at each reconfiguration.
        hardwareEncoder.onEncodedFrame = { _ ->
            bgHandler.post { onEncodedFrameInternal() }
        }
        hardwareEncoder.onError = { e ->
            bgHandler.post {
                Log.e(TAG, "Hardware encoder reported an error", e)
                _status.value = CaptureStatus.Error(e.message ?: "Encoder error")
                cleanupInternal()
            }
        }

        val newSurface = hardwareEncoder.createInputSurface(
            EncoderConfig.forResolution(newConfig.widthPx, newConfig.heightPx)
        )

        // Resize the logical VirtualDisplay (size/density) and repoint its surface at the new,
        // correctly-sized encoder input surface. There's necessarily a brief moment without a
        // continuously-valid surface (the old encoder/surface is already stopped above), unlike
        // Phase 5's ImageReader swap which could overlap old/new — MediaCodec's input surface
        // can't be resized in place, so this gap is unavoidable for a real resolution change.
        display.resize(newConfig.widthPx, newConfig.heightPx, newConfig.densityDpi)
        display.surface = newSurface

        // update{} instead of read-then-copy-then-assign: since onEncodedFrameInternal() also
        // runs on this same handler thread between dispatches, the atomic update avoids
        // clobbering a frame-count bump that lands between our read of `current` and our write.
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

    /** Returns the active encoder's codec name (to verify hardware vs. software encoding), or null if not capturing. */
    fun encoderCodecName(): String? = hardwareEncoder.codecName()

    /** Runs only on captureHandler's thread. */
    private fun cleanupInternal() {
        virtualDisplay?.release()
        virtualDisplay = null
        hardwareEncoder.stop()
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
