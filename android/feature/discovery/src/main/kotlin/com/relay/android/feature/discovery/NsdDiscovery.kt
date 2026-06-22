package com.relay.android.feature.discovery

import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Handler
import android.os.Looper
import android.util.Log
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.nio.charset.Charset
import javax.inject.Inject
import javax.inject.Singleton

private const val SERVICE_TYPE = "_relay._tcp."
private const val TAG = "NsdDiscovery"
private const val RETRY_DELAY_MS = 2000L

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
    private val deviceMap = mutableMapOf<String, DiscoveredDevice>()

    fun startAdvertising(port: Int) {
        if (registrationListener != null) return

        val serviceInfo = NsdServiceInfo().apply {
            serviceName = deviceRegistry.localDeviceId
            serviceType = SERVICE_TYPE
            setPort(port)
            setAttribute("deviceName", deviceRegistry.localDeviceName)
            setAttribute("platform", "android")
            setAttribute("protocolVersion", "1.0")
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
                deviceMap.remove(info.serviceName)
                _devices.value = deviceMap.values.toList()
            }

            override fun onDiscoveryStopped(serviceType: String) {
                Log.d(TAG, "Discovery stopped for $serviceType")
            }

            override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {
                Log.e(TAG, "Start discovery failed: $errorCode")
                discoveryListener = null
                mainHandler.postDelayed({ startDiscovery() }, RETRY_DELAY_MS)
            }

            override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {
                Log.e(TAG, "Stop discovery failed: $errorCode")
                discoveryListener = null
                mainHandler.postDelayed({ startDiscovery() }, RETRY_DELAY_MS)
            }
        }
        discoveryListener = listener
        nsdManager.discoverServices(SERVICE_TYPE, NsdManager.PROTOCOL_DNS_SD, listener)
    }

    fun stopDiscovery() {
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
        stopDiscovery()
        startDiscovery()
    }

    @Suppress("DEPRECATION")
    private fun resolveService(serviceInfo: NsdServiceInfo) {
        val resolveListener = object : NsdManager.ResolveListener {
            override fun onResolveFailed(info: NsdServiceInfo, errorCode: Int) {
                Log.e(TAG, "Resolve failed for ${info.serviceName}: $errorCode")
            }

            override fun onServiceResolved(info: NsdServiceInfo) {
                val deviceId = info.serviceName
                if (deviceId == deviceRegistry.localDeviceId) {
                    // Skip our own advertised service.
                    return
                }

                val attributes = info.attributes
                val deviceName = attributes["deviceName"]?.toString(Charset.defaultCharset())
                    ?: deviceId
                val platformStr = attributes["platform"]?.toString(Charset.defaultCharset())
                val platform = platformFromString(platformStr)

                val device = DiscoveredDevice(
                    deviceId = deviceId,
                    deviceName = deviceName,
                    platform = platform,
                    host = info.host?.hostAddress ?: "",
                    port = info.port
                )
                deviceMap[deviceId] = device
                _devices.value = deviceMap.values.toList()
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
}
