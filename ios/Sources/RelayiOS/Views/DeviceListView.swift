import Foundation
import RelayShared

public struct DeviceListItem: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let platform: DevicePlatform
    public let capabilities: DeviceCapabilities
    public let protocolVersion: String

    public init(from device: DiscoveredDevice) {
        self.id = device.id
        self.name = device.name
        self.platform = device.platform
        self.capabilities = device.capabilities
        self.protocolVersion = device.protocolVersion
    }

    public var platformIcon: String {
        switch platform {
        case .macOS: return "desktopcomputer"
        case .iOS: return "iphone"
        case .android: return "phone"
        case .web: return "globe"
        }
    }

    public var platformDisplayName: String {
        switch platform {
        case .macOS: return "Mac"
        case .iOS: return "iPhone/iPad"
        case .android: return "Android"
        case .web: return "Web"
        }
    }

    public var capabilityDescriptions: [String] {
        capabilities.descriptions
    }
}
