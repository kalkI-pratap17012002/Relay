package com.relay.android.feature.discovery

data class DiscoveredDevice(
    val deviceId: String,
    val deviceName: String,
    val platform: relay.Relay.Platform,
    val host: String,
    val port: Int,
    val capabilities: List<relay.Relay.DeviceCapability> = emptyList()
)

fun relay.Relay.Platform.displayIcon(): String = when (this) {
    relay.Relay.Platform.PLATFORM_MACOS -> "🍎"
    relay.Relay.Platform.PLATFORM_IOS -> "📱"
    relay.Relay.Platform.PLATFORM_ANDROID -> "🤖"
    relay.Relay.Platform.PLATFORM_WEB -> "🌐"
    else -> "❓"
}
