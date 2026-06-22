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
            Log.e(TAG, "Failed to create PeerConnection")
            _state.value = CastSessionState.Failed("PeerConnection creation failed")
            return
        }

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
                pc.setLocalDescription(noopSdpObserver(), sdp)
                signalingClient.sendOffer(localDeviceId, targetDeviceId, sdp.description)
            }

            override fun onCreateFailure(error: String) {
                Log.e(TAG, "createOffer failed: $error")
                _state.value = CastSessionState.Failed(error)
            }
        }, MediaConstraints())
    }

    private fun handleSignalingMessage(message: relay.Relay.SignalingMessage) {
        val pc = webRtcClient.currentPeerConnection() ?: return
        when (message.payloadCase) {
            relay.Relay.SignalingMessage.PayloadCase.SDP -> {
                val sdpMessage = message.sdp
                if (sdpMessage.type == "answer") {
                    val description = SessionDescription(SessionDescription.Type.ANSWER, sdpMessage.sdp)
                    pc.setRemoteDescription(noopSdpObserver(), description)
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
                _state.value = CastSessionState.Failed("ICE connection failed")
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

    fun stopCast() {
        hardwareEncoder.onCastFrame = null
        encoderFactory = null
        webRtcClient.close()
        signalingClient.disconnect()
        scope?.cancel()
        scope = null
        _state.value = CastSessionState.Disconnected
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
