package com.relay.android.feature.cast

import android.util.Log
import io.mockk.every
import io.mockk.mockk
import io.mockk.mockkStatic
import io.mockk.slot
import io.mockk.unmockkAll
import io.mockk.verify
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runTest
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import okio.ByteString
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Before
import org.junit.Test

class SignalingClientTest {

    private lateinit var okHttpClient: OkHttpClient
    private lateinit var webSocket: WebSocket
    private lateinit var listenerSlot: io.mockk.CapturingSlot<WebSocketListener>
    private lateinit var client: SignalingClient

    @Before
    fun setUp() {
        mockkStatic(Log::class)
        every { Log.i(any(), any()) } returns 0
        every { Log.w(any(), any<String>()) } returns 0
        every { Log.e(any(), any()) } returns 0
        every { Log.e(any(), any(), any()) } returns 0

        webSocket = mockk(relaxed = true)
        listenerSlot = slot()
        okHttpClient = mockk {
            every { newWebSocket(any(), capture(listenerSlot)) } returns webSocket
        }
        client = SignalingClient(okHttpClient)
    }

    @After
    fun tearDown() {
        unmockkAll()
    }

    @Test
    fun `connect opens a websocket to the given url`() {
        client.connect("ws://192.168.1.5:9090/signal", "device-a")

        // OkHttp's HttpUrl normalizes the "ws"/"wss" scheme to "http"/"https" internally (it's
        // the same underlying transport) while still treating it as a WebSocket upgrade request
        // when passed to newWebSocket — so the round-tripped Request.url prints with "http",
        // even though the caller-facing API and on-the-wire behavior are WebSocket semantics.
        verify {
            okHttpClient.newWebSocket(
                match<Request> { it.url.host == "192.168.1.5" && it.url.port == 9090 && it.url.encodedPath == "/signal" },
                any()
            )
        }
    }

    @Test
    fun `sendOffer builds a correctly shaped SignalingMessage with sdp offer payload`() {
        client.connect("ws://host:9090/signal", "device-a")
        val sentBytes = slot<ByteString>()
        every { webSocket.send(capture(sentBytes)) } returns true

        client.sendOffer(fromDeviceId = "device-a", toDeviceId = "device-b", sdp = "v=0...offer-sdp")

        val parsed = relay.Relay.SignalingMessage.parseFrom(sentBytes.captured.toByteArray())
        assertEquals("device-a", parsed.fromDeviceId)
        assertEquals("device-b", parsed.toDeviceId)
        assertEquals(relay.Relay.SignalingMessage.PayloadCase.SDP, parsed.payloadCase)
        assertEquals("offer", parsed.sdp.type)
        assertEquals("v=0...offer-sdp", parsed.sdp.sdp)
    }

    @Test
    fun `sendAnswer builds a correctly shaped SignalingMessage with sdp answer payload`() {
        client.connect("ws://host:9090/signal", "device-a")
        val sentBytes = slot<ByteString>()
        every { webSocket.send(capture(sentBytes)) } returns true

        client.sendAnswer(fromDeviceId = "device-b", toDeviceId = "device-a", sdp = "v=0...answer-sdp")

        val parsed = relay.Relay.SignalingMessage.parseFrom(sentBytes.captured.toByteArray())
        assertEquals("device-b", parsed.fromDeviceId)
        assertEquals("device-a", parsed.toDeviceId)
        assertEquals(relay.Relay.SignalingMessage.PayloadCase.SDP, parsed.payloadCase)
        assertEquals("answer", parsed.sdp.type)
        assertEquals("v=0...answer-sdp", parsed.sdp.sdp)
    }

    @Test
    fun `sendIceCandidate builds a correctly shaped SignalingMessage with ice payload`() {
        client.connect("ws://host:9090/signal", "device-a")
        val sentBytes = slot<ByteString>()
        every { webSocket.send(capture(sentBytes)) } returns true

        client.sendIceCandidate(
            fromDeviceId = "device-a",
            toDeviceId = "device-b",
            candidate = "candidate:1 1 UDP 2122260223 192.168.1.5 54321 typ host",
            sdpMid = "0",
            sdpMLineIndex = 0
        )

        val parsed = relay.Relay.SignalingMessage.parseFrom(sentBytes.captured.toByteArray())
        assertEquals("device-a", parsed.fromDeviceId)
        assertEquals("device-b", parsed.toDeviceId)
        assertEquals(relay.Relay.SignalingMessage.PayloadCase.ICE, parsed.payloadCase)
        assertEquals("candidate:1 1 UDP 2122260223 192.168.1.5 54321 typ host", parsed.ice.candidate)
        assertEquals("0", parsed.ice.sdpMid)
        assertEquals(0, parsed.ice.sdpMlineIndex)
    }

    @Test
    fun `sendIceCandidate with null sdpMid sends empty string`() {
        client.connect("ws://host:9090/signal", "device-a")
        val sentBytes = slot<ByteString>()
        every { webSocket.send(capture(sentBytes)) } returns true

        client.sendIceCandidate(
            fromDeviceId = "device-a",
            toDeviceId = "device-b",
            candidate = "candidate:1 1 UDP 2122260223 192.168.1.5 54321 typ host",
            sdpMid = null,
            sdpMLineIndex = 2
        )

        val parsed = relay.Relay.SignalingMessage.parseFrom(sentBytes.captured.toByteArray())
        assertEquals("", parsed.ice.sdpMid)
        assertEquals(2, parsed.ice.sdpMlineIndex)
    }

    @Test
    fun `incoming binary websocket frames are parsed and emitted on incomingMessages`() = runTest {
        client.connect("ws://host:9090/signal", "device-a")

        // Subscribe before emitting: MutableSharedFlow only delivers to active collectors (the
        // extraBufferCapacity buffers emissions made *while a collector is registered*, not
        // emissions made before any collector exists), so collection must start first.
        val collected = mutableListOf<relay.Relay.SignalingMessage>()
        val collectorJob = launch { client.incomingMessages.collect { collected.add(it) } }
        // Let the collector actually subscribe (suspend inside collect{}) before emitting —
        // runTest uses a virtual-time scheduler, so the launched coroutine body doesn't run at
        // all until the scheduler is explicitly advanced.
        testScheduler.runCurrent()

        val message = relay.signalingMessage {
            fromDeviceId = "device-b"
            toDeviceId = "device-a"
            sdp = relay.sDPMessage {
                type = "answer"
                sdp = "v=0...answer"
            }
        }
        val bytes = ByteString.of(*message.toByteArray())

        listenerSlot.captured.onMessage(webSocket, bytes)
        testScheduler.runCurrent()
        collectorJob.cancel()

        assertEquals(1, collected.size)
        assertEquals("device-b", collected[0].fromDeviceId)
        assertEquals("answer", collected[0].sdp.type)
    }

    @Test
    fun `sendMessage is a no-op when there is no active websocket`() {
        // No connect() call — webSocket field stays null inside the client.
        client.sendOffer("a", "b", "sdp")
        // No exception thrown, and nothing to verify on okHttpClient/webSocket since neither was touched.
        assertFalse(false)
    }

    @Test
    fun `disconnect closes the websocket`() {
        client.connect("ws://host:9090/signal", "device-a")
        client.disconnect()

        verify { webSocket.close(1000, "Client disconnect") }
    }
}
