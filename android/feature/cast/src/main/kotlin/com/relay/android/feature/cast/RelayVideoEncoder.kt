package com.relay.android.feature.cast

import android.util.Log
import com.relay.android.feature.capture.EncodedFrame
import org.webrtc.EncodedImage
import org.webrtc.VideoCodecInfo
import org.webrtc.VideoCodecStatus
import org.webrtc.VideoEncoder
import org.webrtc.VideoEncoderFactory
import java.nio.ByteBuffer

private const val TAG = "RelayVideoEncoder"

/**
 * Wraps Relay's own MediaCodec-based [com.relay.android.feature.capture.HardwareEncoder] (from
 * `:feature:capture`, built in Phase 6) as a WebRTC [VideoEncoder].
 *
 * Standard WebRTC Android usage expects a `VideoSource`/`VideoCapturer` that hands WebRTC RAW
 * frames, which WebRTC then encodes itself via its own internal encoder. That path is wrong for
 * Relay: `HardwareEncoder` already produces hardware-encoded H.264 Annex-B bytes from the
 * MediaProjection virtual display surface (zero-copy), and re-decoding+re-encoding through
 * WebRTC's pipeline would throw that away for no benefit. Instead, this class plugs into WebRTC's
 * lower-level custom encoder injection point (`VideoEncoderFactory`/`VideoEncoder`): WebRTC's RTP
 * packetizer calls [encode] expecting it to eventually invoke the [VideoEncoder.Callback] with an
 * [EncodedImage] — but instead of actually encoding inside [encode] (a no-op here), already
 * hardware-encoded frames are pushed in asynchronously via [feedEncodedFrame] as they arrive from
 * `HardwareEncoder.onEncodedFrame`. WebRTC's packetizer only cares that `onEncodedFrame` callbacks
 * arrive in roughly the cadence/shape it expects (H.264 Annex-B keyframe/delta frames with
 * monotonic capture timestamps) — it does not require those callbacks to be driven synchronously
 * from inside `encode()`.
 *
 * Width/height must be supplied (from the active capture resolution) since `EncodedFrame` itself
 * carries no dimension metadata — WebRTC's H.264 RTP packetizer does not strictly require correct
 * width/height on every frame (real dimensions live in the SPS NAL unit already present in the
 * encoded bytes), but supplying them keeps `EncodedImage` honest for any consumer that inspects it.
 *
 * KNOWN LIMITATION: because encode() never touches the VideoFrame WebRTC hands it, WebRTC's
 * send-side bandwidth estimation (GCC/transport-cc) and pacing logic — which normally key off
 * encode() being invoked once per captured frame with real timing — receive no signal about
 * this encoder's actual cadence or back-pressure. feedEncodedFrame() pushes frames asynchronously
 * from HardwareEncoder's own thread with no flow control against WebRTC's expected capture cadence.
 * This is acceptable for an initial integration on a quiet local network, but before validating
 * behavior under real network congestion, this gap should be revisited — likely by having
 * setRateAllocation()/the VideoSource's frame-rate hints drive HardwareEncoder's bitrate via the
 * existing HardwareEncoder.setBitrate() API, closing the loop WebRTC expects.
 */
class RelayVideoEncoder(
    private val frameWidth: Int,
    private val frameHeight: Int
) : VideoEncoder {

    private var callback: VideoEncoder.Callback? = null

    /** Pushes an already hardware-encoded frame (from HardwareEncoder.onEncodedFrame) into the
     * WebRTC pipeline. Must be called after [initEncode] and before [release]. */
    fun feedEncodedFrame(frame: EncodedFrame) {
        val cb = callback
        if (cb == null) {
            Log.w(TAG, "feedEncodedFrame called before initEncode (or after release) — dropping frame")
            return
        }
        val buffer = ByteBuffer.allocateDirect(frame.data.size).apply {
            put(frame.data)
            rewind()
        }
        val encodedImage = EncodedImage.builder()
            .setBuffer(buffer) { /* no native release callback needed; buffer is JVM-heap-backed */ }
            .setEncodedWidth(frameWidth)
            .setEncodedHeight(frameHeight)
            .setCaptureTimeMs(frame.presentationTimeUs / 1000)
            .setFrameType(
                if (frame.isKeyFrame) EncodedImage.FrameType.VideoFrameKey else EncodedImage.FrameType.VideoFrameDelta
            )
            .setRotation(0)
            .createEncodedImage()

        val codecSpecificInfo = VideoEncoder.CodecSpecificInfoH264()
        cb.onEncodedFrame(encodedImage, codecSpecificInfo)
    }

    override fun initEncode(settings: VideoEncoder.Settings, callback: VideoEncoder.Callback): VideoCodecStatus {
        this.callback = callback
        return VideoCodecStatus.OK
    }

    override fun release(): VideoCodecStatus {
        callback = null
        return VideoCodecStatus.OK
    }

    /** No-op: WebRTC's RTP packetizer drives this expecting synchronous encode-then-callback, but
     * Relay's frames arrive asynchronously from HardwareEncoder's own output thread via
     * [feedEncodedFrame] instead. */
    override fun encode(frame: org.webrtc.VideoFrame, encodeInfo: VideoEncoder.EncodeInfo): VideoCodecStatus =
        VideoCodecStatus.OK

    override fun setRateAllocation(
        allocation: VideoEncoder.BitrateAllocation,
        frameRate: Int
    ): VideoCodecStatus = VideoCodecStatus.OK

    override fun getScalingSettings(): VideoEncoder.ScalingSettings = VideoEncoder.ScalingSettings.OFF

    override fun getImplementationName(): String = "RelayHardwareEncoder"
}

/**
 * [VideoEncoderFactory] that always returns a single [RelayVideoEncoder] instance regardless of
 * the codec WebRTC negotiated, since Relay only ever produces H.264 Annex-B from
 * [com.relay.android.feature.capture.HardwareEncoder]. [supportedCodecs] advertises H.264 so SDP
 * negotiation on the remote side picks a compatible codec.
 */
class RelayVideoEncoderFactory(
    private val frameWidth: Int,
    private val frameHeight: Int
) : VideoEncoderFactory {

    /** The single encoder instance fed by [com.relay.android.feature.capture.HardwareEncoder]'s
     * onEncodedFrame callback. Exposed so [CastSender] can wire HardwareEncoder output into it. */
    val encoder = RelayVideoEncoder(frameWidth, frameHeight)

    override fun createEncoder(info: VideoCodecInfo): VideoEncoder = encoder

    override fun getSupportedCodecs(): Array<VideoCodecInfo> = arrayOf(
        VideoCodecInfo(
            "H264",
            mapOf(
                VideoCodecInfo.H264_FMTP_PROFILE_LEVEL_ID to VideoCodecInfo.H264_CONSTRAINED_BASELINE_3_1,
                VideoCodecInfo.H264_FMTP_LEVEL_ASYMMETRY_ALLOWED to "1",
                VideoCodecInfo.H264_FMTP_PACKETIZATION_MODE to "1"
            ),
            emptyList()
        )
    )
}
