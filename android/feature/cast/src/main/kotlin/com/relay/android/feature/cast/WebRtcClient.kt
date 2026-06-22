package com.relay.android.feature.cast

import android.content.Context
import android.util.Log
import dagger.hilt.android.qualifiers.ApplicationContext
import org.webrtc.DefaultVideoDecoderFactory
import org.webrtc.EglBase
import org.webrtc.PeerConnection
import org.webrtc.PeerConnectionFactory
import org.webrtc.VideoEncoderFactory
import javax.inject.Inject
import javax.inject.Singleton

private const val TAG = "WebRtcClient"

/** Default STUN-only ICE server set. A public STUN server is an acceptable internet dependency
 * for NAT traversal (it never carries media/file data — only used to discover public IP/port
 * mappings); Relay's zero-cloud guarantee is about the data plane, not ICE bootstrapping. */
fun defaultIceServers(): List<PeerConnection.IceServer> = listOf(
    PeerConnection.IceServer.builder("stun:stun.l.google.com:19302").createIceServer()
)

/**
 * Thin wrapper around [PeerConnectionFactory]/[PeerConnection] lifecycle. The real
 * `io.getstream:stream-webrtc-android:1.3.1` AAR (a Maven-Central-published, API-compatible fork
 * of the now-defunct `org.webrtc:google-webrtc` JCenter artifact) resolved successfully in this
 * environment, so everything in this file compiles against the genuine `org.webrtc.*` native API
 * — there is no abstraction-interface fallback here.
 */
@Singleton
class WebRtcClient @Inject constructor(
    @ApplicationContext private val context: Context
) {
    private var peerConnectionFactory: PeerConnectionFactory? = null
    private var peerConnection: PeerConnection? = null
    private var eglBase: EglBase? = null

    /**
     * Initializes the native WebRTC stack and builds a [PeerConnectionFactory] wired with
     * [encoderFactory] as the video encoder so the RTP packetizer consumes frames pushed in by
     * [RelayVideoEncoder.feedEncodedFrame] rather than re-encoding raw frames through WebRTC's own
     * internal software/hardware encoder pipeline.
     */
    fun initialize(encoderFactory: VideoEncoderFactory? = null) {
        if (peerConnectionFactory != null) {
            Log.w(TAG, "initialize() called while already initialized — closing previous factory first")
            close()
        }
        val initOptions = PeerConnectionFactory.InitializationOptions.builder(context)
            .setEnableInternalTracer(true)
            .createInitializationOptions()
        PeerConnectionFactory.initialize(initOptions)

        val eb = EglBase.create()
        eglBase = eb

        val builder = PeerConnectionFactory.builder()
            .setVideoDecoderFactory(DefaultVideoDecoderFactory(eb.eglBaseContext))
        if (encoderFactory != null) {
            builder.setVideoEncoderFactory(encoderFactory)
        }
        peerConnectionFactory = builder.createPeerConnectionFactory()
    }

    fun createPeerConnection(
        iceServers: List<PeerConnection.IceServer> = defaultIceServers(),
        observer: PeerConnection.Observer
    ): PeerConnection? {
        peerConnection?.let {
            Log.w(TAG, "createPeerConnection called with an existing connection still active — closing it first")
            it.close()
        }
        peerConnection = null
        val rtcConfig = PeerConnection.RTCConfiguration(iceServers).apply {
            sdpSemantics = PeerConnection.SdpSemantics.UNIFIED_PLAN
        }
        val pc = peerConnectionFactory?.createPeerConnection(rtcConfig, observer)
        if (pc == null) {
            Log.w(TAG, "createPeerConnection returned null — factory not initialized?")
        }
        peerConnection = pc
        return pc
    }

    fun factory(): PeerConnectionFactory? = peerConnectionFactory

    fun currentPeerConnection(): PeerConnection? = peerConnection

    /**
     * The shared [EglBase.Context] backing this client's [PeerConnectionFactory] decoder/encoder
     * pipeline. A [org.webrtc.SurfaceViewRenderer] rendering a remote [org.webrtc.VideoTrack] must
     * be initialized with this same context so the renderer's GL surface shares the EGL context
     * the decoded frames live in. Null until [initialize] has been called.
     */
    fun eglBaseContext(): EglBase.Context? = eglBase?.eglBaseContext

    fun close() {
        peerConnection?.close()
        peerConnection = null
        peerConnectionFactory?.dispose()
        peerConnectionFactory = null
        eglBase?.release()
        eglBase = null
    }
}
