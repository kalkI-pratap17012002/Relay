package com.relay.android.feature.discovery

import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Handler
import android.os.Looper
import android.util.Log
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.concurrent.ConcurrentHashMap
import javax.inject.Inject
import javax.inject.Singleton

private const val SERVICE_TYPE = "_relay._tcp."
private const val TAG = "NsdDiscovery"
private const val RETRY_DELAY_MS = 2000L
private const val PROTOCOL_VERSION = "1.0.0"
private const val DEFAULT_CAPS = "transfer,cast_send,cast_receive,subtitles"
private const val SERVICE_NAME_PREFIX = "Relay"
private const val SERVICE_NAME_SEPARATOR = "|"

@Singleton
class NsdDiscovery @Inject constructor(
    private val nsdManager: NsdManager,
    private val deviceRegistry: DeviceRegistry
) {
    private val _devices = MutableStateFlow<List<DiscoveredDevice>>(emptyList())
    val devices: StateFlow<List<DiscoveredDevice>> = _devices.asStateFlow()

    private val mainHandler = Handler(Looper.getMainLooper())
    private var registrationListener: NsdManager.RegistrationListener? = null
    private var discoveryListener: NsdManager.DiscoveryListener? = null
    private var pendingRetry: Runnable? = null
    private val deviceMap = ConcurrentHashMap<String, DiscoveredDevice>()

    fun startAdvertising(port: Int) {
        if (registrationListener != null) return

        val serviceInfo = NsdServiceInfo().apply {
            serviceName = encodeServiceName(
                deviceRegistry.localDeviceId,
                "android",
                deviceRegistry.localDeviceName
            )
            serviceType = SERVICE_TYPE
            setPort(port)
            setAttribute("id", deviceRegistry.localDeviceId)
            setAttribute("name", deviceRegistry.localDeviceName)
            setAttribute("platform", "android")
            setAttribute("version", PROTOCOL_VERSION)
            setAttribute("caps", DEFAULT_CAPS)
        }

        val listener = object : NsdManager.RegistrationListener {
            override fun onServiceRegistered(info: NsdServiceInfo) {
                Log.d(TAG, "Service registered: ${info.serviceName}")
            }

            override fun onRegistrationFailed(info: NsdServiceInfo, errorCode: Int) {
                Log.e(TAG, "Registration failed for ${info.serviceName}: $errorCode")
                registrationListener = null
            }

            override fun onServiceUnregistered(info: NsdServiceInfo) {
                Log.d(TAG, "Service unregistered: ${info.serviceName}")
            }

            override fun onUnregistrationFailed(info: NsdServiceInfo, errorCode: Int) {
                Log.e(TAG, "Unregistration failed for ${info.serviceName}: $errorCode")
            }
        }
        registrationListener = listener
        nsdManager.registerService(serviceInfo, NsdManager.PROTOCOL_DNS_SD, listener)
    }

    fun stopAdvertising() {
        registrationListener?.let {
            try {
                nsdManager.unregisterService(it)
            } catch (e: IllegalArgumentException) {
                Log.w(TAG, "Listener already unregistered", e)
            }
        }
        registrationListener = null
    }

    fun startDiscovery() {
        mainHandler.post { startDiscoveryInternal() }
    }

    private fun startDiscoveryInternal() {
        if (discoveryListener != null) return

        val listener = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(serviceType: String) {
                Log.d(TAG, "Discovery started for $serviceType")
            }

            override fun onServiceFound(info: NsdServiceInfo) {
                Log.d(TAG, "Service found: ${info.serviceName}")
                resolveService(info)
            }

            override fun onServiceLost(info: NsdServiceInfo) {
                Log.d(TAG, "Service lost: ${info.serviceName}")
                val parsed = decodeServiceName(info.serviceName)
                val key = parsed?.deviceId ?: info.serviceName
                deviceMap.remove(key)
                _devices.value = deviceMap.values.sortedBy { it.deviceName }
            }

            override fun onDiscoveryStopped(serviceType: String) {
                Log.d(TAG, "Discovery stopped for $serviceType")
            }

            override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {
                Log.e(TAG, "Start discovery failed: $errorCode")
                discoveryListener = null
                val retryRunnable = Runnable { startDiscovery() }
                pendingRetry = retryRunnable
                mainHandler.postDelayed(retryRunnable, RETRY_DELAY_MS)
            }

            override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {
                Log.w(TAG, "stopServiceDiscovery failed with code $errorCode — assuming discovery may still be active")
                discoveryListener = null
            }
        }
        discoveryListener = listener
        nsdManager.discoverServices(SERVICE_TYPE, NsdManager.PROTOCOL_DNS_SD, listener)
    }

    fun stopDiscovery() {
        pendingRetry?.let { mainHandler.removeCallbacks(it) }
        pendingRetry = null

        val listener = discoveryListener ?: return
        // Dispatch via the main handler to avoid the known NsdManager deadlock when
        // stopServiceDiscovery is invoked directly from within a discovery callback.
        mainHandler.post {
            try {
                nsdManager.stopServiceDiscovery(listener)
            } catch (e: IllegalArgumentException) {
                Log.w(TAG, "Listener already stopped", e)
            }
        }
        discoveryListener = null
    }

    fun refresh() {
        mainHandler.post {
            val oldListener = discoveryListener
            if (oldListener != null) {
                try {
                    nsdManager.stopServiceDiscovery(oldListener)
                } catch (e: IllegalArgumentException) {
                    Log.w(TAG, "stopServiceDiscovery failed during refresh", e)
                }
                discoveryListener = null
            }
            startDiscoveryInternal()
        }
    }

    @Suppress("DEPRECATION")
    private fun resolveService(serviceInfo: NsdServiceInfo) {
        val resolveListener = object : NsdManager.ResolveListener {
            override fun onResolveFailed(info: NsdServiceInfo, errorCode: Int) {
                Log.e(TAG, "Resolve failed for ${info.serviceName}: $errorCode")
            }

            override fun onServiceResolved(info: NsdServiceInfo) {
                val attributes = info.attributes
                val parsed = decodeServiceName(info.serviceName)

                val deviceId = parsed?.deviceId
                    ?: attributes["id"]?.toString(Charsets.UTF_8)
                    ?: info.serviceName
                if (deviceId == deviceRegistry.localDeviceId) return

                val deviceName = parsed?.deviceName
                    ?: attributes["name"]?.toString(Charsets.UTF_8)
                    ?: deviceId
                val platform = parsed?.platform
                    ?: platformFromString(attributes["platform"]?.toString(Charsets.UTF_8))
                val version = attributes["version"]?.toString(Charsets.UTF_8) ?: PROTOCOL_VERSION
                val capabilities = parseCaps(attributes["caps"]?.toString(Charsets.UTF_8))

                val device = DiscoveredDevice(
                    deviceId = deviceId,
                    deviceName = deviceName,
                    platform = platform,
                    host = info.host?.hostAddress ?: "",
                    port = info.port,
                    capabilities = capabilities,
                    protocolVersion = version
                )
                deviceMap[deviceId] = device
                _devices.value = deviceMap.values.sortedBy { it.deviceName }
            }
        }
        nsdManager.resolveService(serviceInfo, resolveListener)
    }

    private fun platformFromString(value: String?): relay.Relay.Platform = when (value) {
        "android" -> relay.Relay.Platform.PLATFORM_ANDROID
        "macos" -> relay.Relay.Platform.PLATFORM_MACOS
        "ios" -> relay.Relay.Platform.PLATFORM_IOS
        "web" -> relay.Relay.Platform.PLATFORM_WEB
        else -> relay.Relay.Platform.PLATFORM_UNKNOWN
    }

    private fun parseCaps(capsStr: String?): List<relay.Relay.DeviceCapability> {
        if (capsStr.isNullOrBlank()) return emptyList()
        return capsStr.split(",").mapNotNull { cap ->
            when (cap.trim()) {
                "transfer" -> relay.Relay.DeviceCapability.CAPABILITY_TRANSFER
                "cast_send" -> relay.Relay.DeviceCapability.CAPABILITY_CAST_SEND
                "cast_receive" -> relay.Relay.DeviceCapability.CAPABILITY_CAST_RECEIVE
                "subtitles" -> relay.Relay.DeviceCapability.CAPABILITY_SUBTITLES
                else -> null
            }
        }
    }

    companion object {
        fun encodeServiceName(deviceId: String, platform: String, deviceName: String): String {
            val safeName = deviceName.replace(SERVICE_NAME_SEPARATOR, "-")
            return "$SERVICE_NAME_PREFIX$SERVICE_NAME_SEPARATOR$deviceId$SERVICE_NAME_SEPARATOR$platform$SERVICE_NAME_SEPARATOR$safeName"
        }

        data class DecodedServiceName(
            val deviceId: String,
            val platform: relay.Relay.Platform,
            val deviceName: String
        )

        fun decodeServiceName(serviceName: String): DecodedServiceName? {
            val parts = serviceName.split(SERVICE_NAME_SEPARATOR, limit = 4)
            if (parts.size != 4 || parts[0] != SERVICE_NAME_PREFIX) return null
            val platform = when (parts[2]) {
                "android" -> relay.Relay.Platform.PLATFORM_ANDROID
                "macos" -> relay.Relay.Platform.PLATFORM_MACOS
                "ios" -> relay.Relay.Platform.PLATFORM_IOS
                "web" -> relay.Relay.Platform.PLATFORM_WEB
                else -> relay.Relay.Platform.PLATFORM_UNKNOWN
            }
            return DecodedServiceName(
                deviceId = parts[1],
                platform = platform,
                deviceName = parts[3]
            )
        }
    }
}
