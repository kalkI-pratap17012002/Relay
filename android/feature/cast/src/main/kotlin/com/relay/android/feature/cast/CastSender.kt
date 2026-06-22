package com.relay.android.feature.cast

import android.util.Log
import com.relay.android.feature.capture.HardwareEncoder
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import org.webrtc.IceCandidate
import org.webrtc.MediaConstraints
import org.webrtc.PeerConnection
import org.webrtc.SdpObserver
import org.webrtc.SessionDescription
import javax.inject.Inject
import javax.inject.Singleton

private const val TAG = "CastSender"
private const val VIDEO_TRACK_ID = "relay-screen-cast"
private const val SUBTITLE_DATA_CHANNEL_LABEL = "relay-subtitles"

// THREADING NOTE: PeerConnection.Observer/DataChannel.Observer callbacks fire on WebRTC's
// internal signaling thread, not the caller's thread. stopCast()/stopListening() are expected
// to be called from the main thread. There is currently no explicit lock serializing these —
// MutableStateFlow's CAS protects individual field updates, but a callback racing a concurrent
// stop() could still observe/mutate a partially-torn-down WebRtcClient. Acceptable for now given
// this is a single-user local app with no concurrent multi-session use, but worth hardening with
// the same single-handler-thread pattern used in MediaProjectionCapture if this becomes a problem.

/**
 * Drives the SENDING side of a screen-cast session: takes the local hardware-encoded screen
 * capture stream (from `:feature:capture`'s [HardwareEncoder], Phase 6) and offers it to a remote
 * device over a WebRTC peer connection, using [SignalingClient] to exchange the SDP offer/answer
 * and ICE candidates out-of-band.
 *
 * The video encoder injection (real H.264 bytes -> WebRTC RTP packetizer via [RelayVideoEncoder])
 * is wired through [WebRtcClient.initialize]. There is no real signaling server anywhere in this
 * repo and no second device/network available in this environment to actually complete an
 * offer/answer/ICE handshake end-to-end — that is explicitly out of scope to verify here (same
 * category as every other device/network-dependent gate in prior phases). What IS real and
 * complete: the SDP offer creation, local description set, signaling dispatch, and remote
 * answer/ICE-candidate handling wired below.
 */
@Singleton
class CastSender @Inject constructor(
    private val webRtcClient: WebRtcClient,
    private val signalingClient: SignalingClient,
    private val hardwareEncoder: HardwareEncoder
) {
    private val _state = MutableStateFlow<CastSessionState>(CastSessionState.Idle)
    val state: StateFlow<CastSessionState> = _state

    private var scope: CoroutineScope? = null
    private var encoderFactory: RelayVideoEncoderFactory? = null
    private var localDeviceId: String? = null
    private var targetDeviceId: String? = null

    /**
     * Data channel for subtitle cue transport (spec requirement, Phase 7). The cue-generation
     * logic itself lands in Phase 8 — this phase only needs the channel wired and a way to push
     * raw bytes over it once cues exist. Created locally (in-band negotiation, not pre-negotiated)
     * immediately after the PeerConnection is created, same as the video track.
     */
    private var subtitleDataChannel: org.webrtc.DataChannel? = null

    fun startCast(
        targetDeviceId: String,
        signalingUrl: String,
        localDeviceId: String,
        frameWidth: Int,
        frameHeight: Int
    ) {
        this.localDeviceId = localDeviceId
        this.targetDeviceId = targetDeviceId
        _state.value = CastSessionState.Connecting(targetDeviceId)

        val factory = RelayVideoEncoderFactory(frameWidth, frameHeight)
        encoderFactory = factory
        // Tap HardwareEncoder's secondary listener slot (additive — MediaProjectionCapture keeps
        // owning onEncodedFrame for its own frame-count bookkeeping) and forward every encoded
        // frame straight into the custom WebRTC VideoEncoder.
        hardwareEncoder.onCastFrame = { frame -> factory.encoder.feedEncodedFrame(frame) }

        webRtcClient.initialize(encoderFactory = factory)
        signalingClient.connect(signalingUrl, localDeviceId)

        val pc = webRtcClient.createPeerConnection(observer = senderObserver())
        if (pc == null) {
            failAndCleanup("PeerConnection creation failed")
            return
        }

        val dataChannelInit = org.webrtc.DataChannel.Init().apply {
            ordered = true
        }
        subtitleDataChannel = pc.createDataChannel(SUBTITLE_DATA_CHANNEL_LABEL, dataChannelInit)
        subtitleDataChannel?.registerObserver(object : org.webrtc.DataChannel.Observer {
            override fun onBufferedAmountChange(amount: Long) {}
            override fun onStateChange() {
                Log.i(TAG, "Subtitle data channel state: ${subtitleDataChannel?.state()}")
            }
            override fun onMessage(buffer: org.webrtc.DataChannel.Buffer) {
                // Subtitle cues flow OUT on this channel from the sender side in Phase 8;
                // inbound messages here would be unexpected for a sender, just log them.
                Log.d(TAG, "Unexpected inbound message on sender's subtitle channel")
            }
        })

        val videoSource = webRtcClient.factory()?.createVideoSource(/* isScreencast = */ true)
        if (videoSource != null) {
            val videoTrack = webRtcClient.factory()?.createVideoTrack(VIDEO_TRACK_ID, videoSource)
            if (videoTrack != null) {
                pc.addTrack(videoTrack)
            }
        }

        val sessionScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        scope = sessionScope
        sessionScope.launch {
            signalingClient.incomingMessages.collect { message ->
                handleSignalingMessage(message)
            }
        }

        pc.createOffer(object : SdpObserver by noopSdpObserver() {
            override fun onCreateSuccess(sdp: SessionDescription) {
                pc.setLocalDescription(sdpObserverFailingTo("setLocalDescription(offer)"), sdp)
                signalingClient.sendOffer(localDeviceId, targetDeviceId, sdp.description)
            }

            override fun onCreateFailure(error: String) {
                failAndCleanup("createOffer failed: $error")
            }
        }, MediaConstraints())
    }

    /** Tears down every native/transport resource this session holds and transitions to
     * [CastSessionState.Failed]. Must be the single path any failure (null peer connection,
     * SDP create/set failure, ICE failure) routes through so a failed attempt never leaks the
     * peer connection, factory, data channel, or signaling socket and a retry starts clean. */
    private fun failAndCleanup(reason: String) {
        Log.e(TAG, "Cast failed: $reason")
        hardwareEncoder.onCastFrame = null
        encoderFactory = null
        subtitleDataChannel?.dispose()
        subtitleDataChannel = null
        webRtcClient.close()
        signalingClient.disconnect()
        scope?.cancel()
        scope = null
        _state.value = CastSessionState.Failed(reason)
    }

    /** [SdpObserver] for setLocalDescription/setRemoteDescription calls that routes any failure
     * through [failAndCleanup] instead of silently logging it, so a broken SDP exchange surfaces
     * to [state] and triggers full resource cleanup rather than leaving the session half-formed. */
    private fun sdpObserverFailingTo(context: String): SdpObserver = object : SdpObserver {
        override fun onCreateSuccess(sdp: SessionDescription?) {}
        override fun onSetSuccess() {}
        override fun onCreateFailure(error: String?) {
            failAndCleanup("$context: create failed — $error")
        }
        override fun onSetFailure(error: String?) {
            failAndCleanup("$context: set failed — $error")
        }
    }

    private fun handleSignalingMessage(message: relay.Relay.SignalingMessage) {
        val pc = webRtcClient.currentPeerConnection() ?: return
        when (message.payloadCase) {
            relay.Relay.SignalingMessage.PayloadCase.SDP -> {
                val sdpMessage = message.sdp
                if (sdpMessage.type == "answer") {
                    val description = SessionDescription(SessionDescription.Type.ANSWER, sdpMessage.sdp)
                    pc.setRemoteDescription(sdpObserverFailingTo("setRemoteDescription(answer)"), description)
                    val target = targetDeviceId
                    if (target != null) {
                        _state.value = CastSessionState.Connected(target)
                    }
                }
            }
            relay.Relay.SignalingMessage.PayloadCase.ICE -> {
                val ice = message.ice
                pc.addIceCandidate(IceCandidate(ice.sdpMid, ice.sdpMlineIndex, ice.candidate))
            }
            else -> Unit
        }
    }

    private fun senderObserver(): PeerConnection.Observer = object : PeerConnection.Observer {
        override fun onIceCandidate(candidate: IceCandidate) {
            val from = localDeviceId ?: return
            val to = targetDeviceId ?: return
            signalingClient.sendIceCandidate(from, to, candidate.sdp, candidate.sdpMid, candidate.sdpMLineIndex)
        }

        override fun onIceConnectionChange(newState: PeerConnection.IceConnectionState) {
            Log.i(TAG, "ICE connection state: $newState")
            if (newState == PeerConnection.IceConnectionState.FAILED) {
                failAndCleanup("ICE connection failed")
            }
        }

        override fun onConnectionChange(newState: PeerConnection.PeerConnectionState) {
            Log.i(TAG, "Peer connection state: $newState")
        }

        override fun onSignalingChange(newState: PeerConnection.SignalingState) {}
        override fun onIceConnectionReceivingChange(receiving: Boolean) {}
        override fun onIceGatheringChange(newState: PeerConnection.IceGatheringState) {}
        override fun onIceCandidatesRemoved(candidates: Array<out IceCandidate>) {}
        override fun onAddStream(stream: org.webrtc.MediaStream) {}
        override fun onRemoveStream(stream: org.webrtc.MediaStream) {}
        override fun onDataChannel(channel: org.webrtc.DataChannel) {}
        override fun onRenegotiationNeeded() {}
        override fun onAddTrack(receiver: org.webrtc.RtpReceiver, streams: Array<out org.webrtc.MediaStream>) {}
    }

    /** Sends a subtitle cue's raw bytes over the [subtitleDataChannel]. The cue-generation logic
     * lives in Phase 8; this is the transport entry point it will call into. No-op if the channel
     * doesn't exist yet (no active cast) or isn't open. */
    fun sendSubtitleCueBytes(data: ByteArray) {
        val buffer = org.webrtc.DataChannel.Buffer(java.nio.ByteBuffer.wrap(data), false)
        subtitleDataChannel?.send(buffer)
    }

    fun stopCast() {
        hardwareEncoder.onCastFrame = null
        encoderFactory = null
        subtitleDataChannel?.dispose()
        subtitleDataChannel = null
        webRtcClient.close()
        signalingClient.disconnect()
        scope?.cancel()
        scope = null
        _state.value = CastSessionState.Disconnected
    }

    /**
     * Activity lifecycle hook (spec requirement, Phase 7). For a screen-cast sender, the actual
     * screen capture/encode pipeline runs through Phase 5's foreground service independent of
     * whether the casting app's own UI is visible — so pausing the host Activity must NOT disable
     * the outgoing video track or tear down the peer connection; the whole point of the foreground
     * service is that casting continues while this app is backgrounded. This hook exists so future
     * phases have a place to add backgrounded-specific behavior (e.g. reducing bitrate) without
     * touching MainActivity again.
     */
    fun onActivityPaused() {
        Log.i(TAG, "Activity paused — screen cast continues via foreground service, video track remains enabled")
    }

    fun onActivityResumed() {
        Log.i(TAG, "Activity resumed")
    }
}

/** Minimal no-op [SdpObserver] for fire-and-forget setLocalDescription/setRemoteDescription calls
 * where only the createOffer/createAnswer success path needs custom handling. */
fun noopSdpObserver(): SdpObserver = object : SdpObserver {
    override fun onCreateSuccess(sdp: SessionDescription) {}
    override fun onSetSuccess() {}
    override fun onCreateFailure(error: String) {
        Log.w(TAG, "SDP create failure: $error")
    }
    override fun onSetFailure(error: String) {
        Log.w(TAG, "SDP set failure: $error")
    }
}
