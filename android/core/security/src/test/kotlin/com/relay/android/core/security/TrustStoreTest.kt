package com.relay.android.core.security

import android.content.Context
import android.content.SharedPreferences
import io.mockk.every
import io.mockk.mockk
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class TrustStoreTest {

    private fun fakePrefs(initial: String? = null): SharedPreferences {
        var stored = initial
        val editor = mockk<SharedPreferences.Editor>(relaxed = true)
        every { editor.putString(any(), any()) } answers {
            stored = secondArg()
            editor
        }
        every { editor.apply() } answers {}

        val prefs = mockk<SharedPreferences>()
        every { prefs.getString(any(), any()) } answers { stored ?: secondArg() }
        every { prefs.edit() } returns editor
        return prefs
    }

    private fun newTrustStore(prefs: SharedPreferences = fakePrefs()): TrustStore {
        val context = mockk<Context> {
            every { getSharedPreferences(any(), any()) } returns prefs
        }
        return TrustStore(context)
    }

    private fun sampleDevice(
        deviceId: String = "device-1",
        deviceName: String = "Pixel",
        publicKey: ByteArray = byteArrayOf(1, 2, 3, 4)
    ) = TrustedDevice(
        deviceId = deviceId,
        deviceName = deviceName,
        platform = relay.Relay.Platform.PLATFORM_ANDROID,
        publicKey = publicKey,
        pairedAtMillis = 1_000L
    )

    @Test
    fun `trust then isTrusted returns true for that device`() {
        val store = newTrustStore()
        val device = sampleDevice()

        store.trust(device)

        assertTrue(store.isTrusted(device.deviceId))
    }

    @Test
    fun `revoke removes a device and isTrusted returns false`() {
        val store = newTrustStore()
        val device = sampleDevice()
        store.trust(device)

        store.revoke(device.deviceId)

        assertFalse(store.isTrusted(device.deviceId))
    }

    @Test
    fun `getTrustedDevice returns the correct device with matching public key`() {
        val store = newTrustStore()
        val publicKey = byteArrayOf(9, 8, 7, 6, 5)
        val device = sampleDevice(publicKey = publicKey)
        store.trust(device)

        val result = store.getTrustedDevice(device.deviceId)

        assertTrue(result != null)
        assertTrue(publicKey.contentEquals(result!!.publicKey))
        assertEquals(device.deviceName, result.deviceName)
    }

    @Test
    fun `untrusted device id returns false from isTrusted`() {
        val store = newTrustStore()

        assertFalse(store.isTrusted("never-added-device"))
    }

    @Test
    fun `getTrustedDevice returns null for unknown device`() {
        val store = newTrustStore()

        assertNull(store.getTrustedDevice("unknown"))
    }

    @Test
    fun `trusted devices persist across TrustStore instances sharing the same prefs`() {
        val prefs = fakePrefs()
        val firstStore = newTrustStore(prefs)
        val device = sampleDevice()
        firstStore.trust(device)

        val secondStore = newTrustStore(prefs)

        assertTrue(secondStore.isTrusted(device.deviceId))
    }
}
