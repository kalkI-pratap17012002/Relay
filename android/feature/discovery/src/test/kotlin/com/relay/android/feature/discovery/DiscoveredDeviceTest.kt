package com.relay.android.feature.discovery

import org.junit.Assert.assertEquals
import org.junit.Test
import relay.Relay.Platform

class DiscoveredDeviceTest {

    @Test
    fun `equal devices with same fields are equal`() {
        val a = DiscoveredDevice(
            deviceId = "id-1",
            deviceName = "Pixel 8",
            platform = Platform.PLATFORM_ANDROID,
            host = "192.168.1.10",
            port = 9000
        )
        val b = DiscoveredDevice(
            deviceId = "id-1",
            deviceName = "Pixel 8",
            platform = Platform.PLATFORM_ANDROID,
            host = "192.168.1.10",
            port = 9000
        )
        assertEquals(a, b)
    }

    @Test
    fun `displayIcon returns robot for android`() {
        assertEquals("🤖", Platform.PLATFORM_ANDROID.displayIcon())
    }

    @Test
    fun `displayIcon returns apple for macos`() {
        assertEquals("🍎", Platform.PLATFORM_MACOS.displayIcon())
    }

    @Test
    fun `displayIcon returns phone for ios`() {
        assertEquals("📱", Platform.PLATFORM_IOS.displayIcon())
    }

    @Test
    fun `displayIcon returns globe for web`() {
        assertEquals("🌐", Platform.PLATFORM_WEB.displayIcon())
    }

    @Test
    fun `displayIcon returns question mark for unknown`() {
        assertEquals("❓", Platform.PLATFORM_UNKNOWN.displayIcon())
    }
}
