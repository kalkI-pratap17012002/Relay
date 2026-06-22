package com.relay.android.feature.discovery

import android.content.Context
import android.content.SharedPreferences
import io.mockk.every
import io.mockk.mockk
import org.junit.Assert.assertEquals
import org.junit.Test

class DeviceRegistryTest {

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

    @Test
    fun `localDeviceId generates once and is cached on repeated calls`() {
        val prefs = fakePrefs(initial = null)
        val context = mockk<Context> {
            every { getSharedPreferences(any(), any()) } returns prefs
        }
        val registry = DeviceRegistry(context)

        val first = registry.localDeviceId
        val second = registry.localDeviceId

        assertEquals(first, second)
    }

    @Test
    fun `localDeviceId returns existing stored value unchanged`() {
        val existingId = "fixed-uuid-1234"
        val prefs = fakePrefs(initial = existingId)
        val context = mockk<Context> {
            every { getSharedPreferences(any(), any()) } returns prefs
        }
        val registry = DeviceRegistry(context)

        assertEquals(existingId, registry.localDeviceId)
    }
}
