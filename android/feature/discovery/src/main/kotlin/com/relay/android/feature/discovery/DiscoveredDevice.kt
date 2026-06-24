package com.relay.android.feature.discovery

enum class ConnectionStatus { DISCOVERED, RESOLVING, AVAILABLE }

data class DiscoveredDevice(
    val deviceId: String,
    val deviceName: String,
    val platform: relay.Relay.Platform,
    val host: String,
    val port: Int,
    val capabilities: List<relay.Relay.DeviceCapability> = emptyList(),
    val protocolVersion: String = "1.0.0",
    val status: ConnectionStatus = ConnectionStatus.AVAILABLE
)

fun relay.Relay.Platform.displayIcon(): String = when (this) {
    relay.Relay.Platform.PLATFORM_MACOS -> "🍎"
    relay.Relay.Platform.PLATFORM_IOS -> "📱"
    relay.Relay.Platform.PLATFORM_ANDROID -> "🤖"
    relay.Relay.Platform.PLATFORM_WEB -> "🌐"
    else -> "❓"
}
