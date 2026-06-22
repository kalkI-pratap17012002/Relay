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
            Log.e(TAG, "Failed to create PeerConnection for incoming offer")
            _state.value = CastSessionState.Failed("PeerConnection creation failed")
            return
        }

        val offerDescription = SessionDescription(SessionDescription.Type.OFFER, sdp)
        pc.setRemoteDescription(object : SdpObserver by noopSdpObserver() {
            override fun onSetSuccess() {
                pc.createAnswer(object : SdpObserver by noopSdpObserver() {
                    override fun onCreateSuccess(answer: SessionDescription) {
                        pc.setLocalDescription(noopSdpObserver(), answer)
                        val local = localDeviceId ?: return
                        signalingClient.sendAnswer(local, fromDeviceId, answer.description)
                    }

                    override fun onCreateFailure(error: String) {
                        Log.e(TAG, "createAnswer failed: $error")
                        _state.value = CastSessionState.Failed(error)
                    }
                }, MediaConstraints())
            }

            override fun onSetFailure(error: String) {
                Log.e(TAG, "setRemoteDescription(offer) failed: $error")
                _state.value = CastSessionState.Failed(error)
            }
        }, offerDescription)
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
