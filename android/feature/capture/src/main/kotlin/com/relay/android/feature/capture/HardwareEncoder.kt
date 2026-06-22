package com.relay.android.feature.capture

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.os.Bundle
import android.util.Log
import android.view.Surface
import java.nio.ByteBuffer
import javax.inject.Inject
import javax.inject.Singleton

private const val TAG = "HardwareEncoder"

/** dequeueOutputBuffer poll timeout. Short enough to notice stop() promptly, long enough to avoid busy-spinning. */
private const val DEQUEUE_TIMEOUT_US = 10_000L

/** How long stop() waits for the output thread to drain before giving up and releasing anyway. */
private const val OUTPUT_THREAD_JOIN_TIMEOUT_MS = 1_000L

data class EncodedFrame(
    val data: ByteArray,
    val presentationTimeUs: Long,
    val isKeyFrame: Boolean
) {
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is EncodedFrame) return false
        return data.contentEquals(other.data) &&
            presentationTimeUs == other.presentationTimeUs &&
            isKeyFrame == other.isKeyFrame
    }

    override fun hashCode(): Int {
        var result = data.contentHashCode()
        result = 31 * result + presentationTimeUs.hashCode()
        result = 31 * result + isKeyFrame.hashCode()
        return result
    }
}

/**
 * Wraps a surface-input [MediaCodec] encoder. The [Surface] returned by [createInputSurface] is
 * meant to be handed directly to [android.media.projection.MediaProjection.createVirtualDisplay]
 * — frames rendered by the system compositor land straight in the codec's input without any
 * intermediate copy (no ImageReader, no manual buffer feeding).
 *
 * Thread-safety note: this class does NOT itself provide the single-writer serialization that
 * [MediaProjectionCapture] relies on for its own mediaProjection/virtualDisplay fields — callers
 * (specifically MediaProjectionCapture) are responsible for only calling createInputSurface()/
 * stop() from their own serialized thread (captureHandler). The one piece of genuine internal
 * concurrency here is intentional and self-contained: [startOutputLoop] spins up its own
 * dedicated thread because MediaCodec.dequeueOutputBuffer(timeout) is a blocking poll and must
 * not run on the caller's thread (which would otherwise block captureHandler for up to
 * DEQUEUE_TIMEOUT_US per iteration). `codec`/`running`/`outputThread` are only mutated from
 * createInputSurface()/stop(), which callers must not invoke concurrently with each other.
 */
@Singleton
class HardwareEncoder @Inject constructor() {
    private var codec: MediaCodec? = null
    private var outputThread: Thread? = null
    @Volatile private var running = false

    var onEncodedFrame: ((EncodedFrame) -> Unit)? = null
    var onError: ((Throwable) -> Unit)? = null

    /**
     * Secondary, additive tap for encoded frames, alongside [onEncodedFrame]. [MediaProjectionCapture]
     * owns [onEncodedFrame] for its own frame-count bookkeeping (see its class doc on serializing
     * all capture-state mutation onto captureHandler); this second hook lets `:feature:cast`'s
     * CastSender observe the same encoded H.264 stream for forwarding into a WebRTC peer
     * connection without contending over the single [onEncodedFrame] slot. Invoked synchronously,
     * on the same encoder output thread as [onEncodedFrame] — callers needing their own thread
     * confinement must re-post, same as [onEncodedFrame] consumers do.
     */
    var onCastFrame: ((EncodedFrame) -> Unit)? = null

    /**
     * Creates and starts the codec in surface-input mode. Returns the Surface the
     * VirtualDisplay should render into — this IS the codec's input surface (zero-copy).
     */
    fun createInputSurface(config: EncoderConfig): Surface {
        val format = buildInputFormat(config)
        val mc = MediaCodec.createEncoderByType(config.mimeType)

        val codecName = mc.name
        if (!isHardwareCodec(codecName)) {
            Log.w(
                TAG,
                "Selected encoder '$codecName' looks like a software fallback, not hardware-backed. " +
                    "createEncoderByType() picks the platform default for this MIME type, which is " +
                    "typically (but not guaranteed to be) hardware-accelerated."
            )
        } else {
            Log.i(TAG, "Using encoder: $codecName")
        }

        mc.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        val surface = mc.createInputSurface()
        mc.start()
        codec = mc
        running = true
        startOutputLoop(mc)
        return surface
    }

    /** Adjusts the live bitrate without restarting the codec, via MediaCodec.setParameters(). */
    fun setBitrate(newBitrateBps: Int) {
        val mc = codec ?: return
        try {
            val bundle = Bundle().apply { putInt(MediaCodec.PARAMETER_KEY_VIDEO_BITRATE, newBitrateBps) }
            mc.setParameters(bundle)
        } catch (e: Exception) {
            Log.w(TAG, "Failed to adjust bitrate dynamically", e)
        }
    }

    /** Requests an immediate keyframe (useful after packet loss in a future WebRTC integration). */
    fun requestKeyFrame() {
        val mc = codec ?: return
        try {
            val bundle = Bundle().apply { putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0) }
            mc.setParameters(bundle)
        } catch (e: Exception) {
            Log.w(TAG, "Failed to request keyframe", e)
        }
    }

    /** Returns the actual codec name in use, to verify hardware (not software) encoding. */
    fun codecName(): String? = codec?.name

    fun stop() {
        running = false
        val thread = outputThread
        outputThread = null
        if (thread != null) {
            try {
                thread.join(OUTPUT_THREAD_JOIN_TIMEOUT_MS)
            } catch (e: InterruptedException) {
                Log.w(TAG, "Interrupted while waiting for encoder output thread to finish", e)
            }
            if (thread.isAlive) {
                // Output thread may still be inside dequeueOutputBuffer()/getOutputBuffer() —
                // releasing the codec out from under it would be a use-after-release race.
                // Skip the release; this leaks the codec in this rare case, which is safer
                // than crashing.
                Log.w(TAG, "Output thread did not terminate within timeout — skipping codec release to avoid use-after-release race")
                return
            }
        }
        try {
            codec?.stop()
            codec?.release()
        } catch (e: Exception) {
            Log.w(TAG, "Error stopping codec", e)
        }
        codec = null
    }

    private fun startOutputLoop(mc: MediaCodec) {
        val thread = Thread({
            val bufferInfo = MediaCodec.BufferInfo()
            while (running) {
                try {
                    val outIndex = mc.dequeueOutputBuffer(bufferInfo, DEQUEUE_TIMEOUT_US)
                    if (outIndex >= 0) {
                        val outBuffer: ByteBuffer? = mc.getOutputBuffer(outIndex)
                        if (outBuffer != null && bufferInfo.size > 0) {
                            // Per-frame allocation tradeoff: a fresh ByteArray is allocated for every
                            // encoded frame rather than reusing a pooled buffer, trading some GC
                            // pressure for simplicity (no buffer-lifecycle/ownership bookkeeping).
                            val data = ByteArray(bufferInfo.size)
                            outBuffer.position(bufferInfo.offset)
                            outBuffer.get(data, 0, bufferInfo.size)
                            val isKeyFrame = (bufferInfo.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME) != 0
                            // Callers (e.g. MediaProjectionCapture) typically re-post this onto their
                            // own handler queue with bgHandler.post { ... } — there is no backpressure
                            // on that queue today, so a slow consumer can let posted work pile up.
                            val frame = EncodedFrame(data, bufferInfo.presentationTimeUs, isKeyFrame)
                            onEncodedFrame?.invoke(frame)
                            onCastFrame?.invoke(frame)
                        }
                        mc.releaseOutputBuffer(outIndex, false)
                    }
                } catch (e: Exception) {
                    if (running) {
                        Log.e(TAG, "Encoder output loop error", e)
                        onError?.invoke(e)
                        running = false
                    }
                }
            }
        }, "HardwareEncoder-Output")
        thread.start()
        outputThread = thread
    }

    companion object {
        /**
         * Builds the MediaFormat used to configure the encoder. Pulled out as a pure function
         * (no MediaCodec instance involved) so its construction logic is unit-testable on the
         * plain JVM despite MediaFormat itself being an Android stub class there — tests can at
         * least exercise the surrounding decision logic (e.g. isHardwareCodec) and this function
         * is documented as the seam to extend if MediaFormat gains real JVM behavior.
         */
        fun buildInputFormat(config: EncoderConfig): MediaFormat {
            val format = MediaFormat.createVideoFormat(config.mimeType, config.widthPx, config.heightPx).apply {
                setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
                setInteger(MediaFormat.KEY_BIT_RATE, config.bitrateBps)
                setInteger(MediaFormat.KEY_FRAME_RATE, config.frameRate)
                setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, config.iFrameIntervalSeconds)
                setInteger(MediaFormat.KEY_PROFILE, MediaCodecInfo.CodecProfileLevel.AVCProfileBaseline)
                setInteger(MediaFormat.KEY_BITRATE_MODE, MediaCodecInfo.EncoderCapabilities.BITRATE_MODE_CBR)
            }
            // KEY_LATENCY (low-latency mode) is not supported by all codecs/API levels. Setting an
            // unsupported key on some OEM implementations can throw at configure() time rather than
            // simply being ignored, so we set it defensively and swallow any failure.
            try {
                format.setInteger(MediaFormat.KEY_LATENCY, 1)
            } catch (e: Exception) {
                Log.w(TAG, "KEY_LATENCY not supported on this codec/API level — skipping", e)
            }
            return format
        }

        /**
         * Heuristic check for whether [codecName] looks like a software (vs hardware-backed)
         * encoder. MediaCodec.createEncoderByType() picks the platform's default encoder for the
         * given MIME type, which is typically — but not guaranteed to be — hardware-accelerated.
         * Software fallbacks on AOSP are conventionally named "OMX.google.*" (or, on newer
         * Codec2-based devices, "c2.android.*"); OEM hardware codecs use vendor-prefixed names
         * (e.g. "OMX.qcom.*", "c2.qti.*", "OMX.Exynos.*", "c2.mtk.*"). This is a best-effort
         * heuristic, not a guarantee — full verification requires a real device.
         */
        fun isHardwareCodec(codecName: String): Boolean {
            val lower = codecName.lowercase()
            return !lower.contains("omx.google") &&
                !lower.contains("c2.android") &&
                !lower.contains("google")
        }
    }
}
