package com.relay.android.feature.cast

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class CastSessionStateTest {

    @Test
    fun `Idle is a singleton-like data object equal to itself`() {
        assertEquals(CastSessionState.Idle, CastSessionState.Idle)
    }

    @Test
    fun `Disconnected is a singleton-like data object equal to itself`() {
        assertEquals(CastSessionState.Disconnected, CastSessionState.Disconnected)
    }

    @Test
    fun `Connecting with same targetDeviceId are equal`() {
        val a = CastSessionState.Connecting("device-1")
        val b = CastSessionState.Connecting("device-1")
        assertEquals(a, b)
    }

    @Test
    fun `Connecting with different targetDeviceId are not equal`() {
        val a = CastSessionState.Connecting("device-1")
        val b = CastSessionState.Connecting("device-2")
        assertNotEquals(a, b)
    }

    @Test
    fun `Connected with same targetDeviceId are equal`() {
        val a = CastSessionState.Connected("device-1")
        val b = CastSessionState.Connected("device-1")
        assertEquals(a, b)
    }

    @Test
    fun `Failed with same reason are equal`() {
        val a = CastSessionState.Failed("ICE connection failed")
        val b = CastSessionState.Failed("ICE connection failed")
        assertEquals(a, b)
    }

    @Test
    fun `Failed with different reason are not equal`() {
        val a = CastSessionState.Failed("ICE connection failed")
        val b = CastSessionState.Failed("PeerConnection creation failed")
        assertNotEquals(a, b)
    }

    @Test
    fun `Connecting and Connected with same id are not equal to each other`() {
        val connecting: CastSessionState = CastSessionState.Connecting("device-1")
        val connected: CastSessionState = CastSessionState.Connected("device-1")
        assertNotEquals(connecting, connected)
    }

    @Test
    fun `is-checks correctly discriminate sealed subtypes`() {
        val states: List<CastSessionState> = listOf(
            CastSessionState.Idle,
            CastSessionState.Connecting("d1"),
            CastSessionState.Connected("d1"),
            CastSessionState.Failed("oops"),
            CastSessionState.Disconnected
        )
        assertTrue(states[0] is CastSessionState.Idle)
        assertTrue(states[1] is CastSessionState.Connecting)
        assertTrue(states[2] is CastSessionState.Connected)
        assertTrue(states[3] is CastSessionState.Failed)
        assertTrue(states[4] is CastSessionState.Disconnected)
    }
}
