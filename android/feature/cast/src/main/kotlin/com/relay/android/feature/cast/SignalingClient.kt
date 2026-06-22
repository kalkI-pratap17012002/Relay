package com.relay.android.feature.cast

import android.util.Log
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import okio.ByteString
import javax.inject.Inject
import javax.inject.Singleton

private const val TAG = "SignalingClient"

/** Connection lifecycle as observed by the WebSocket listener callbacks. */
sealed interface SignalingConnectionState {
    object Idle : SignalingConnectionState
    object Connecting : SignalingConnectionState
    object Connected : SignalingConnectionState
    data class Failed(val reason: String) : SignalingConnectionState
    data class Closed(val code: Int, val reason: String) : SignalingConnectionState
}

/**
 * Thin WebSocket transport for [relay.Relay.SignalingMessage] protos, used to bootstrap a WebRTC
 * peer connection (SDP offer/answer + ICE candidate exchange) between two Relay devices on the
 * same local network. There is no signaling server implementation anywhere in this repo (for any
 * platform) — `connect(url, ...)` will not have anything real to talk to in this environment.
 * That is expected: this class defines the correct wire protocol/transport shape, and is unit
 * tested against a fake OkHttpClient/WebSocket rather than a live server.
 */
@Singleton
class SignalingClient @Inject constructor(
    private val okHttpClient: OkHttpClient
) {
    private var webSocket: WebSocket? = null

    private val _incomingMessages = MutableSharedFlow<relay.Relay.SignalingMessage>(extraBufferCapacity = 16)
    val incomingMessages: SharedFlow<relay.Relay.SignalingMessage> = _incomingMessages

    private val _connectionState = MutableStateFlow<SignalingConnectionState>(SignalingConnectionState.Idle)
    val connectionState: StateFlow<SignalingConnectionState> = _connectionState

    fun connect(url: String, localDeviceId: String) {
        _connectionState.value = SignalingConnectionState.Connecting
        val request = Request.Builder().url(url).build()
        webSocket = okHttpClient.newWebSocket(request, object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) {
                Log.i(TAG, "Signaling WebSocket connected as $localDeviceId")
                _connectionState.value = SignalingConnectionState.Connected
            }

            override fun onMessage(webSocket: WebSocket, bytes: ByteString) {
                try {
                    val message = relay.Relay.SignalingMessage.parseFrom(bytes.toByteArray())
                    _incomingMessages.tryEmit(message)
                } catch (e: Exception) {
                    Log.e(TAG, "Failed to parse incoming SignalingMessage", e)
                }
            }

            override fun onMessage(webSocket: WebSocket, text: String) {
                // Signaling messages are always sent as binary protobuf frames; a text frame
                // here would indicate a non-Relay peer or protocol mismatch.
                Log.w(TAG, "Ignoring unexpected text frame on signaling socket: $text")
            }

            override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                Log.e(TAG, "Signaling WebSocket failure", t)
                _connectionState.value = SignalingConnectionState.Failed(t.message ?: "unknown failure")
            }

            override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
                Log.i(TAG, "Signaling WebSocket closed: $code $reason")
                _connectionState.value = SignalingConnectionState.Closed(code, reason)
            }
        })
    }

    fun disconnect() {
        webSocket?.close(1000, "Client disconnect")
        webSocket = null
        _connectionState.value = SignalingConnectionState.Idle
    }

    fun sendOffer(fromDeviceId: String, toDeviceId: String, sdp: String) {
        send(fromDeviceId, toDeviceId, sdpType = "offer", sdp = sdp)
    }

    fun sendAnswer(fromDeviceId: String, toDeviceId: String, sdp: String) {
        send(fromDeviceId, toDeviceId, sdpType = "answer", sdp = sdp)
    }

    fun sendIceCandidate(
        fromDeviceId: String,
        toDeviceId: String,
        candidate: String,
        sdpMid: String?,
        sdpMLineIndex: Int
    ) {
        val message = relay.signalingMessage {
            this.fromDeviceId = fromDeviceId
            this.toDeviceId = toDeviceId
            this.ice = relay.iCECandidate {
                this.candidate = candidate
                this.sdpMid = sdpMid ?: ""
                this.sdpMlineIndex = sdpMLineIndex
            }
        }
        sendMessage(message)
    }

    private fun send(fromDeviceId: String, toDeviceId: String, sdpType: String, sdp: String) {
        val message = relay.signalingMessage {
            this.fromDeviceId = fromDeviceId
            this.toDeviceId = toDeviceId
            this.sdp = relay.sDPMessage {
                this.type = sdpType
                this.sdp = sdp
            }
        }
        sendMessage(message)
    }

    private fun sendMessage(message: relay.Relay.SignalingMessage) {
        val socket = webSocket
        if (socket == null) {
            Log.w(TAG, "sendMessage called with no active WebSocket — dropping message")
            return
        }
        socket.send(ByteString.of(*message.toByteArray()))
    }
}
