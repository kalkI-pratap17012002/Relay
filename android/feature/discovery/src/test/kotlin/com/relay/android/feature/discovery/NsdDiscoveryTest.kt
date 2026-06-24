package com.relay.android.feature.discovery

import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.mockk.every
import io.mockk.mockk
import io.mockk.mockkConstructor
import io.mockk.mockkStatic
import io.mockk.slot
import io.mockk.unmockkAll
import io.mockk.verify
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class NsdDiscoveryTest {

    private lateinit var nsdManager: NsdManager
    private lateinit var deviceRegistry: DeviceRegistry
    private lateinit var discovery: NsdDiscovery

    @Before
    fun setUp() {
        // Looper.getMainLooper() throws "not mocked" under plain JUnit; stub it out.
        mockkStatic(Looper::class)
        every { Looper.getMainLooper() } returns mockk(relaxed = true)

        // android.util.Log methods throw "not mocked" under plain JUnit; stub them out.
        mockkStatic(Log::class)
        every { Log.d(any(), any()) } returns 0
        every { Log.w(any(), any<String>()) } returns 0
        every { Log.w(any(), any<String>(), any()) } returns 0
        every { Log.e(any(), any()) } returns 0
        every { Log.e(any(), any(), any()) } returns 0

        // Make Handler.post / postDelayed run the runnable synchronously so the
        // mainHandler.post { ... } indirection in NsdDiscovery doesn't require a real
        // message loop in this plain-JVM test environment.
        mockkConstructor(Handler::class)
        every { anyConstructed<Handler>().post(any()) } answers {
            firstArg<Runnable>().run()
            true
        }
        every { anyConstructed<Handler>().postDelayed(any(), any<Long>()) } answers {
            // Don't auto-run delayed retries; tests that care about retries assert state only.
            true
        }
        every { anyConstructed<Handler>().removeCallbacks(any()) } returns Unit

        nsdManager = mockk(relaxed = true)
        deviceRegistry = mockk {
            every { localDeviceId } returns "local-device-id"
            every { localDeviceName } returns "Local Device"
        }
        discovery = NsdDiscovery(nsdManager, deviceRegistry)
    }

    @After
    fun tearDown() {
        unmockkAll()
    }

    private fun fakeServiceInfo(
        name: String,
        attributes: Map<String, ByteArray> = emptyMap()
    ): NsdServiceInfo {
        val info = mockk<NsdServiceInfo>(relaxed = true)
        every { info.serviceName } returns name
        every { info.attributes } returns attributes
        every { info.host } returns null
        every { info.port } returns 9000
        return info
    }

    @Test
    fun `onServiceFound triggers resolveService`() {
        val discoveryListenerSlot = slot<NsdManager.DiscoveryListener>()
        every {
            nsdManager.discoverServices(any<String>(), any<Int>(), capture(discoveryListenerSlot))
        } returns Unit

        discovery.startDiscovery()

        val foundInfo = fakeServiceInfo("remote-device")
        discoveryListenerSlot.captured.onServiceFound(foundInfo)

        verify { nsdManager.resolveService(foundInfo, any()) }
    }

    @Test
    fun `onServiceResolved adds non-local device to devices`() {
        val discoveryListenerSlot = slot<NsdManager.DiscoveryListener>()
        every {
            nsdManager.discoverServices(any<String>(), any<Int>(), capture(discoveryListenerSlot))
        } returns Unit

        val resolveListenerSlot = slot<NsdManager.ResolveListener>()
        every {
            nsdManager.resolveService(any<NsdServiceInfo>(), capture(resolveListenerSlot))
        } returns Unit

        discovery.startDiscovery()

        val attributes = mapOf(
            "name" to "Remote Device".toByteArray(Charsets.UTF_8),
            "platform" to "android".toByteArray(Charsets.UTF_8)
        )
        val foundInfo = fakeServiceInfo("remote-device-id", attributes)
        discoveryListenerSlot.captured.onServiceFound(foundInfo)
        resolveListenerSlot.captured.onServiceResolved(foundInfo)

        val devices = discovery.devices.value
        assertEquals(1, devices.size)
        assertEquals("remote-device-id", devices[0].deviceId)
        assertEquals("Remote Device", devices[0].deviceName)
        assertEquals(relay.Relay.Platform.PLATFORM_ANDROID, devices[0].platform)
    }

    @Test
    fun `onServiceResolved ignores local device by encoded name`() {
        val discoveryListenerSlot = slot<NsdManager.DiscoveryListener>()
        every {
            nsdManager.discoverServices(any<String>(), any<Int>(), capture(discoveryListenerSlot))
        } returns Unit

        val resolveListenerSlot = slot<NsdManager.ResolveListener>()
        every {
            nsdManager.resolveService(any<NsdServiceInfo>(), capture(resolveListenerSlot))
        } returns Unit

        discovery.startDiscovery()

        val encodedName = NsdDiscovery.encodeServiceName(
            deviceRegistry.localDeviceId, "android", "Local Device"
        )
        val localInfo = fakeServiceInfo(encodedName)
        discoveryListenerSlot.captured.onServiceFound(localInfo)
        resolveListenerSlot.captured.onServiceResolved(localInfo)

        assertTrue(discovery.devices.value.isEmpty())
    }

    @Test
    fun `onServiceResolved ignores local device by TXT id attribute`() {
        val discoveryListenerSlot = slot<NsdManager.DiscoveryListener>()
        every {
            nsdManager.discoverServices(any<String>(), any<Int>(), capture(discoveryListenerSlot))
        } returns Unit

        val resolveListenerSlot = slot<NsdManager.ResolveListener>()
        every {
            nsdManager.resolveService(any<NsdServiceInfo>(), capture(resolveListenerSlot))
        } returns Unit

        discovery.startDiscovery()

        val attributes = mapOf(
            "id" to deviceRegistry.localDeviceId.toByteArray(Charsets.UTF_8)
        )
        val localInfo = fakeServiceInfo("plain-service-name", attributes)
        discoveryListenerSlot.captured.onServiceFound(localInfo)
        resolveListenerSlot.captured.onServiceResolved(localInfo)

        assertTrue(discovery.devices.value.isEmpty())
    }

    @Test
    fun `onServiceLost removes previously found device`() {
        val discoveryListenerSlot = slot<NsdManager.DiscoveryListener>()
        every {
            nsdManager.discoverServices(any<String>(), any<Int>(), capture(discoveryListenerSlot))
        } returns Unit

        val resolveListenerSlot = slot<NsdManager.ResolveListener>()
        every {
            nsdManager.resolveService(any<NsdServiceInfo>(), capture(resolveListenerSlot))
        } returns Unit

        discovery.startDiscovery()

        val attributes = mapOf(
            "name" to "Remote Device".toByteArray(Charsets.UTF_8),
            "platform" to "android".toByteArray(Charsets.UTF_8)
        )
        val foundInfo = fakeServiceInfo("remote-device-id", attributes)
        discoveryListenerSlot.captured.onServiceFound(foundInfo)
        resolveListenerSlot.captured.onServiceResolved(foundInfo)
        assertEquals(1, discovery.devices.value.size)

        discoveryListenerSlot.captured.onServiceLost(foundInfo)

        assertTrue(discovery.devices.value.isEmpty())
    }

    @Test
    fun `onStartDiscoveryFailed nulls listener without crashing`() {
        val discoveryListenerSlot = slot<NsdManager.DiscoveryListener>()
        every {
            nsdManager.discoverServices(any<String>(), any<Int>(), capture(discoveryListenerSlot))
        } returns Unit

        discovery.startDiscovery()

        discoveryListenerSlot.captured.onStartDiscoveryFailed(SERVICE_TYPE_FOR_TEST, 1)

        // Should not throw, and a retry should now be schedulable again (listener nulled).
        discovery.startDiscovery()
        verify(atLeast = 2) { nsdManager.discoverServices(any<String>(), any<Int>(), any()) }
    }

    @Test
    fun `onStopDiscoveryFailed does not trigger restart`() {
        val discoveryListenerSlot = slot<NsdManager.DiscoveryListener>()
        every {
            nsdManager.discoverServices(any<String>(), any<Int>(), capture(discoveryListenerSlot))
        } returns Unit

        discovery.startDiscovery()

        discoveryListenerSlot.captured.onStopDiscoveryFailed(SERVICE_TYPE_FOR_TEST, 1)

        // onStopDiscoveryFailed must not itself call discoverServices again.
        verify(exactly = 1) { nsdManager.discoverServices(any<String>(), any<Int>(), any()) }
    }

    @Test
    fun `encodeServiceName produces correct Relay pipe format`() {
        val encoded = NsdDiscovery.encodeServiceName("abc-123", "android", "My Phone")
        assertEquals("Relay|abc-123|android|My Phone", encoded)
    }

    @Test
    fun `encodeServiceName replaces pipe in device name`() {
        val encoded = NsdDiscovery.encodeServiceName("abc-123", "ios", "My|Device")
        assertEquals("Relay|abc-123|ios|My-Device", encoded)
    }

    @Test
    fun `decodeServiceName parses all platforms`() {
        val ios = NsdDiscovery.decodeServiceName("Relay|id1|ios|iPhone")
        assertEquals("id1", ios?.deviceId)
        assertEquals(relay.Relay.Platform.PLATFORM_IOS, ios?.platform)
        assertEquals("iPhone", ios?.deviceName)

        val mac = NsdDiscovery.decodeServiceName("Relay|id2|macos|MacBook")
        assertEquals(relay.Relay.Platform.PLATFORM_MACOS, mac?.platform)

        val web = NsdDiscovery.decodeServiceName("Relay|id3|web|Browser")
        assertEquals(relay.Relay.Platform.PLATFORM_WEB, web?.platform)
    }

    @Test
    fun `decodeServiceName returns null for non-Relay names`() {
        assertEquals(null, NsdDiscovery.decodeServiceName("some-device-id"))
        assertEquals(null, NsdDiscovery.decodeServiceName("NotRelay|id|ios|name"))
        assertEquals(null, NsdDiscovery.decodeServiceName("Relay|only-two-parts"))
    }

    @Test
    fun `onServiceResolved parses iOS encoded service name`() {
        val discoveryListenerSlot = slot<NsdManager.DiscoveryListener>()
        every {
            nsdManager.discoverServices(any<String>(), any<Int>(), capture(discoveryListenerSlot))
        } returns Unit

        val resolveListenerSlot = slot<NsdManager.ResolveListener>()
        every {
            nsdManager.resolveService(any<NsdServiceInfo>(), capture(resolveListenerSlot))
        } returns Unit

        discovery.startDiscovery()

        val iosEncodedName = "Relay|ios-device-uuid|ios|My iPhone"
        val attributes = mapOf(
            "version" to "1.0.0".toByteArray(Charsets.UTF_8),
            "caps" to "transfer,cast_send,subtitles".toByteArray(Charsets.UTF_8)
        )
        val foundInfo = fakeServiceInfo(iosEncodedName, attributes)
        discoveryListenerSlot.captured.onServiceFound(foundInfo)
        resolveListenerSlot.captured.onServiceResolved(foundInfo)

        val devices = discovery.devices.value
        assertEquals(1, devices.size)
        assertEquals("ios-device-uuid", devices[0].deviceId)
        assertEquals("My iPhone", devices[0].deviceName)
        assertEquals(relay.Relay.Platform.PLATFORM_IOS, devices[0].platform)
        assertEquals("1.0.0", devices[0].protocolVersion)
        assertTrue(devices[0].capabilities.contains(relay.Relay.DeviceCapability.CAPABILITY_TRANSFER))
        assertTrue(devices[0].capabilities.contains(relay.Relay.DeviceCapability.CAPABILITY_CAST_SEND))
        assertTrue(devices[0].capabilities.contains(relay.Relay.DeviceCapability.CAPABILITY_SUBTITLES))
    }

    @Test
    fun `onServiceResolved parses capabilities from TXT record`() {
        val discoveryListenerSlot = slot<NsdManager.DiscoveryListener>()
        every {
            nsdManager.discoverServices(any<String>(), any<Int>(), capture(discoveryListenerSlot))
        } returns Unit

        val resolveListenerSlot = slot<NsdManager.ResolveListener>()
        every {
            nsdManager.resolveService(any<NsdServiceInfo>(), capture(resolveListenerSlot))
        } returns Unit

        discovery.startDiscovery()

        val attributes = mapOf(
            "id" to "remote-id".toByteArray(Charsets.UTF_8),
            "name" to "Remote".toByteArray(Charsets.UTF_8),
            "platform" to "macos".toByteArray(Charsets.UTF_8),
            "version" to "1.0.0".toByteArray(Charsets.UTF_8),
            "caps" to "transfer,cast_receive".toByteArray(Charsets.UTF_8)
        )
        val foundInfo = fakeServiceInfo("plain-name", attributes)
        discoveryListenerSlot.captured.onServiceFound(foundInfo)
        resolveListenerSlot.captured.onServiceResolved(foundInfo)

        val devices = discovery.devices.value
        assertEquals(1, devices.size)
        assertEquals("remote-id", devices[0].deviceId)
        assertEquals(relay.Relay.Platform.PLATFORM_MACOS, devices[0].platform)
        assertEquals(2, devices[0].capabilities.size)
        assertTrue(devices[0].capabilities.contains(relay.Relay.DeviceCapability.CAPABILITY_TRANSFER))
        assertTrue(devices[0].capabilities.contains(relay.Relay.DeviceCapability.CAPABILITY_CAST_RECEIVE))
    }

    companion object {
        private const val SERVICE_TYPE_FOR_TEST = "_relay._tcp."
    }
}
