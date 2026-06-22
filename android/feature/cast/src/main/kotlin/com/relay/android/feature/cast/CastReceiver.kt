package com.relay.android.feature.cast

import android.util.Log
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import org.webrtc.IceCandidate
import org.webrtc.MediaConstraints
import org.webrtc.PeerConnection
import org.webrtc.SdpObserver
import org.webrtc.SessionDescription
import org.webrtc.VideoTrack
import javax.inject.Inject
import javax.inject.Singleton

private const val TAG = "CastReceiver"
private const val SUBTITLE_DATA_CHANNEL_LABEL = "relay-subtitles"

// THREADING NOTE: PeerConnection.Observer/DataChannel.Observer callbacks fire on WebRTC's
// internal signaling thread, not the caller's thread. stopCast()/stopListening() are expected
// to be called from the main thread. There is currently no explicit lock serializing these —
// MutableStateFlow's CAS protects individual field updates, but a callback racing a concurrent
// stop() could still observe/mutate a partially-torn-down WebRtcClient. Acceptable for now given
// this is a single-user local app with no concurrent multi-session use, but worth hardening with
// the same single-handler-thread pattern used in MediaProjectionCapture if this becomes a problem.

/**
 * Drives the RECEIVING side of a screen-cast session: listens on [SignalingClient] for an
 * incoming SDP offer, creates a [PeerConnection], answers it, exchanges ICE candidates, and
 * exposes the resulting remote [VideoTrack] once the connection's onAddTrack/onTrack fires.
 *
 * Rendering the remote video track requires a `SurfaceViewRenderer` (a real Android View) wired
 * through a Compose `AndroidView` interop layer — building that Composable is substantial
 * additional UI work and is deliberately deferred here, the same "component exists, full
 * rendering/nav wiring deferred to a later pass" pattern already used for several screens in
 * Phases 2-4 (see MainActivity's notes on PairingScreen/TrustedDevicesScreen/TransferScreen).
 * [remoteVideoTrack] is exposed so a future Compose screen can attach a renderer to it directly.
 */
@Singleton
class CastReceiver @Inject constructor(
    private val webRtcClient: WebRtcClient,
    private val signalingClient: SignalingClient
) {
    private val _state = MutableStateFlow<CastSessionState>(CastSessionState.Idle)
    val state: StateFlow<CastSessionState> = _state

    private val _remoteVideoTrack = MutableStateFlow<VideoTrack?>(null)
    val remoteVideoTrack: StateFlow<VideoTrack?> = _remoteVideoTrack

    /** Raw bytes received over the sender-created "relay-subtitles" data channel. Phase 8 will
     * parse these into actual subtitle cues; this phase only needs the transport wired. */
    private val _incomingSubtitleBytes = MutableSharedFlow<ByteArray>(extraBufferCapacity = 16)
    val incomingSubtitleBytes: SharedFlow<ByteArray> = _incomingSubtitleBytes

    private var subtitleDataChannel: org.webrtc.DataChannel? = null

    private var scope: CoroutineScope? = null
    private var localDeviceId: String? = null
    private var remoteDeviceId: String? = null

    fun startListening(signalingUrl: String, localDeviceId: String) {
        this.localDeviceId = localDeviceId
        _state.value = CastSessionState.Connecting(targetDeviceId = "")

        webRtcClient.initialize(encoderFactory = null)
        signalingClient.connect(signalingUrl, localDeviceId)

        val sessionScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        scope = sessionScope
        sessionScope.launch {
            signalingClient.incomingMessages.collect { message ->
                handleSignalingMessage(message)
            }
        }
    }

    private fun handleSignalingMessage(message: relay.Relay.SignalingMessage) {
        when (message.payloadCase) {
            relay.Relay.SignalingMessage.PayloadCase.SDP -> {
                val sdpMessage = message.sdp
                if (sdpMessage.type == "offer") {
                    onOfferReceived(fromDeviceId = message.fromDeviceId, sdp = sdpMessage.sdp)
                }
            }
            relay.Relay.SignalingMessage.PayloadCase.ICE -> {
                val ice = message.ice
                webRtcClient.currentPeerConnection()
                    ?.addIceCandidate(IceCandidate(ice.sdpMid, ice.sdpMlineIndex, ice.candidate))
            }
            else -> Unit
        }
    }

    private fun onOfferReceived(fromDeviceId: String, sdp: String) {
        remoteDeviceId = fromDeviceId
        _state.value = CastSessionState.Connecting(fromDeviceId)

        val pc = webRtcClient.createPeerConnection(observer = receiverObserver(fromDeviceId))
        if (pc == null) {
            failAndCleanup("PeerConnection creation failed")
            return
        }

        val offerDescription = SessionDescription(SessionDescription.Type.OFFER, sdp)
        pc.setRemoteDescription(object : SdpObserver by sdpObserverFailingTo("setRemoteDescription(offer)") {
            override fun onSetSuccess() {
                pc.createAnswer(object : SdpObserver by noopSdpObserver() {
                    override fun onCreateSuccess(answer: SessionDescription) {
                        pc.setLocalDescription(sdpObserverFailingTo("setLocalDescription(answer)"), answer)
                        val local = localDeviceId ?: return
                        signalingClient.sendAnswer(local, fromDeviceId, answer.description)
                    }

                    override fun onCreateFailure(error: String) {
                        failAndCleanup("createAnswer failed: $error")
                    }
                }, MediaConstraints())
            }
        }, offerDescription)
    }

    /** Tears down every native/transport resource this session holds and transitions to
     * [CastSessionState.Failed]. Must be the single path any failure (null peer connection,
     * SDP create/set failure, ICE failure) routes through so a failed attempt never leaks the
     * peer connection, factory, data channel, or signaling socket and a retry starts clean. */
    private fun failAndCleanup(reason: String) {
        Log.e(TAG, "Cast receive failed: $reason")
        subtitleDataChannel?.dispose()
        subtitleDataChannel = null
        webRtcClient.close()
        signalingClient.disconnect()
        scope?.cancel()
        scope = null
        _remoteVideoTrack.value = null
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

    private fun receiverObserver(fromDeviceId: String): PeerConnection.Observer = object : PeerConnection.Observer {
        override fun onIceCandidate(candidate: IceCandidate) {
            val local = localDeviceId ?: return
            signalingClient.sendIceCandidate(local, fromDeviceId, candidate.sdp, candidate.sdpMid, candidate.sdpMLineIndex)
        }

        override fun onAddTrack(receiver: org.webrtc.RtpReceiver, streams: Array<out org.webrtc.MediaStream>) {
            val track = receiver.track()
            if (track is VideoTrack) {
                _remoteVideoTrack.value = track
                _state.value = CastSessionState.Connected(fromDeviceId)
            }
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
        override fun onDataChannel(channel: org.webrtc.DataChannel) {
            if (channel.label() == SUBTITLE_DATA_CHANNEL_LABEL) {
                subtitleDataChannel = channel
                channel.registerObserver(object : org.webrtc.DataChannel.Observer {
                    override fun onBufferedAmountChange(amount: Long) {}
                    override fun onStateChange() {
                        Log.i(TAG, "Subtitle data channel state: ${channel.state()}")
                    }
                    override fun onMessage(buffer: org.webrtc.DataChannel.Buffer) {
                        val bytes = ByteArray(buffer.data.remaining())
                        buffer.data.get(bytes)
                        _incomingSubtitleBytes.tryEmit(bytes)
                    }
                })
            }
        }
        override fun onRenegotiationNeeded() {}
    }

    fun stopListening() {
        subtitleDataChannel?.dispose()
        subtitleDataChannel = null
        webRtcClient.close()
        signalingClient.disconnect()
        scope?.cancel()
        scope = null
        _remoteVideoTrack.value = null
        _state.value = CastSessionState.Disconnected
    }

    /**
     * Activity lifecycle hook (spec requirement, Phase 7). Unlike the sender side, the receiver
     * has no foreground service keeping a render surface alive while backgrounded — if the user
     * backgrounds the app mid-cast, there's nothing consuming the decoded frames anyway, so it IS
     * correct to disable the remote video track here to save CPU/battery, and re-enable on resume.
     */
    fun onActivityPaused() {
        remoteVideoTrack.value?.setEnabled(false)
        Log.i(TAG, "Activity paused — disabled remote video track rendering")
    }

    fun onActivityResumed() {
        remoteVideoTrack.value?.setEnabled(true)
        Log.i(TAG, "Activity resumed — re-enabled remote video track rendering")
    }
}
