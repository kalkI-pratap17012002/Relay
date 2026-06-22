package com.relay.android.feature.cast

import androidx.lifecycle.ViewModel
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.StateFlow
import javax.inject.Inject

/** Default signaling port; there is no real signaling server in this repo (see CastSender's class
 * doc) — this only determines the URL CastSender/CastReceiver attempt to dial. */
private const val DEFAULT_SIGNALING_PORT = 9090

@HiltViewModel
class CastViewModel @Inject constructor(
    private val castSender: CastSender,
    private val castReceiver: CastReceiver
) : ViewModel() {
    val senderState: StateFlow<CastSessionState> = castSender.state
    val receiverState: StateFlow<CastSessionState> = castReceiver.state

    fun startCast(targetDeviceId: String, targetHost: String, localDeviceId: String, frameWidth: Int, frameHeight: Int) {
        val signalingUrl = "ws://$targetHost:$DEFAULT_SIGNALING_PORT/signal"
        castSender.startCast(targetDeviceId, signalingUrl, localDeviceId, frameWidth, frameHeight)
    }

    fun stopCast() = castSender.stopCast()

    fun startListening(localDeviceId: String) {
        castReceiver.startListening("ws://0.0.0.0:$DEFAULT_SIGNALING_PORT/signal", localDeviceId)
    }

    fun stopListening() = castReceiver.stopListening()

    override fun onCleared() {
        castSender.stopCast()
        castReceiver.stopListening()
    }
}
