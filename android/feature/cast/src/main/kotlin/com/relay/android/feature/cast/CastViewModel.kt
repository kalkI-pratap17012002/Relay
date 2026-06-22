package com.relay.android.feature.cast

import androidx.lifecycle.ViewModel
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.StateFlow
import org.webrtc.EglBase
import org.webrtc.VideoTrack
import javax.inject.Inject

/** Default signaling port; there is no real signaling server in this repo (see CastSender's class
 * doc) — this only determines the URL CastSender/CastReceiver attempt to dial. */
private const val DEFAULT_SIGNALING_PORT = 9090

@HiltViewModel
class CastViewModel @Inject constructor(
    private val castSender: CastSender,
    private val castReceiver: CastReceiver,
    private val webRtcClient: WebRtcClient
) : ViewModel() {
    val senderState: StateFlow<CastSessionState> = castSender.state
    val receiverState: StateFlow<CastSessionState> = castReceiver.state
    val remoteVideoTrack: StateFlow<VideoTrack?> = castReceiver.remoteVideoTrack

    fun startCast(targetDeviceId: String, targetHost: String, localDeviceId: String, frameWidth: Int, frameHeight: Int) {
        val signalingUrl = "ws://$targetHost:$DEFAULT_SIGNALING_PORT/signal"
        castSender.startCast(targetDeviceId, signalingUrl, localDeviceId, frameWidth, frameHeight)
    }

    fun stopCast() = castSender.stopCast()

    fun startListening(localDeviceId: String) {
        castReceiver.startListening("ws://0.0.0.0:$DEFAULT_SIGNALING_PORT/signal", localDeviceId)
    }

    fun stopListening() = castReceiver.stopListening()

    /** Shared [EglBase.Context] for initializing a [org.webrtc.SurfaceViewRenderer] that displays
     * [remoteVideoTrack]. Delegates to [WebRtcClient] since that's the single owner of the
     * underlying [EglBase] instance shared by the [androidx.hilt] PeerConnectionFactory. */
    fun eglBaseContext(): EglBase.Context? = webRtcClient.eglBaseContext()

    /** Activity lifecycle hooks (spec requirement, Phase 7) — delegate to whichever side of the
     * cast session is currently active. Both no-op safely if their respective session isn't
     * running (CastSender/CastReceiver methods are null-safe on their internal state). */
    fun onActivityPaused() {
        castSender.onActivityPaused()
        castReceiver.onActivityPaused()
    }

    fun onActivityResumed() {
        castSender.onActivityResumed()
        castReceiver.onActivityResumed()
    }

    override fun onCleared() {
        castSender.stopCast()
        castReceiver.stopListening()
    }
}
