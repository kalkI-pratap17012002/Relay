package com.relay.android.core.security

import android.content.Context
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import org.json.JSONArray
import org.json.JSONObject
import java.util.Base64
import javax.inject.Inject
import javax.inject.Singleton

data class TrustedDevice(
    val deviceId: String,
    val deviceName: String,
    val platform: relay.Relay.Platform,
    val publicKey: ByteArray,
    val pairedAtMillis: Long
) {
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is TrustedDevice) return false
        return deviceId == other.deviceId &&
            deviceName == other.deviceName &&
            platform == other.platform &&
            publicKey.contentEquals(other.publicKey) &&
            pairedAtMillis == other.pairedAtMillis
    }

    override fun hashCode(): Int {
        var result = deviceId.hashCode()
        result = 31 * result + deviceName.hashCode()
        result = 31 * result + platform.hashCode()
        result = 31 * result + publicKey.contentHashCode()
        result = 31 * result + pairedAtMillis.hashCode()
        return result
    }
}

@Singleton
class TrustStore @Inject constructor(
    @ApplicationContext private val context: Context
) {
    private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    private val _trustedDevices = MutableStateFlow(loadFromPrefs())
    val trustedDevices: StateFlow<List<TrustedDevice>> = _trustedDevices.asStateFlow()

    fun isTrusted(deviceId: String): Boolean =
        _trustedDevices.value.any { it.deviceId == deviceId }

    fun trust(device: TrustedDevice) {
        val updated = _trustedDevices.value.filterNot { it.deviceId == device.deviceId } + device
        _trustedDevices.value = updated
        saveToPrefs(updated)
    }

    fun revoke(deviceId: String) {
        val updated = _trustedDevices.value.filterNot { it.deviceId == deviceId }
        _trustedDevices.value = updated
        saveToPrefs(updated)
    }

    fun getTrustedDevice(deviceId: String): TrustedDevice? =
        _trustedDevices.value.firstOrNull { it.deviceId == deviceId }

    private fun loadFromPrefs(): List<TrustedDevice> {
        val json = prefs.getString(KEY_TRUSTED_DEVICES, null) ?: return emptyList()
        return try {
            val array = JSONArray(json)
            (0 until array.length()).mapNotNull { index ->
                try {
                    val obj = array.getJSONObject(index)
                    TrustedDevice(
                        deviceId = obj.getString("deviceId"),
                        deviceName = obj.getString("deviceName"),
                        platform = relay.Relay.Platform.forNumber(obj.getInt("platform"))
                            ?: relay.Relay.Platform.PLATFORM_UNKNOWN,
                        publicKey = Base64.getDecoder().decode(obj.getString("publicKey")),
                        pairedAtMillis = obj.getLong("pairedAtMillis")
                    )
                } catch (e: Exception) {
                    android.util.Log.w("TrustStore", "Skipping corrupt trusted device record at index $index", e)
                    null
                }
            }
        } catch (e: Exception) {
            android.util.Log.w("TrustStore", "Failed to parse trusted devices JSON array, resetting to empty", e)
            emptyList()
        }
    }

    private fun saveToPrefs(devices: List<TrustedDevice>) {
        val array = JSONArray()
        devices.forEach { device ->
            val obj = JSONObject()
            obj.put("deviceId", device.deviceId)
            obj.put("deviceName", device.deviceName)
            obj.put("platform", device.platform.number)
            obj.put("publicKey", Base64.getEncoder().encodeToString(device.publicKey))
            obj.put("pairedAtMillis", device.pairedAtMillis)
            array.put(obj)
        }
        prefs.edit().putString(KEY_TRUSTED_DEVICES, array.toString()).apply()
    }

    companion object {
        private const val PREFS_NAME = "relay_trust_store"
        private const val KEY_TRUSTED_DEVICES = "trusted_devices_json"
    }
}
