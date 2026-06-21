package com.relay.android

import org.junit.Assert.assertEquals
import org.junit.Test
import relay.DeviceInfoKt
import relay.Relay.Platform
import relay.deviceInfo

class ProtoTypesTest {
    @Test
    fun `proto DeviceInfo builds correctly`() {
        val info = deviceInfo {
            deviceId = "test-device-001"
            deviceName = "Test Phone"
            platform = Platform.PLATFORM_ANDROID
            protocolVersion = "1.0"
            port = 9000
        }
        assertEquals("test-device-001", info.deviceId)
        assertEquals(Platform.PLATFORM_ANDROID, info.platform)
        assertEquals(9000, info.port)
    }

    @Test
    fun `proto Platform enum has correct values`() {
        assertEquals(3, Platform.PLATFORM_ANDROID.number)
    }
}
