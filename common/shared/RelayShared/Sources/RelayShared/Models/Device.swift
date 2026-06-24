import Foundation

public enum DevicePlatform: String, Codable, Sendable {
    case macOS = "macos"
    case iOS = "ios"
    case android = "android"
    case web = "web"
}

public struct DeviceCapabilities: OptionSet, Codable, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let transfer = DeviceCapabilities(rawValue: 1 << 0)
    public static let castSend = DeviceCapabilities(rawValue: 1 << 1)
    public static let castReceive = DeviceCapabilities(rawValue: 1 << 2)
    public static let subtitles = DeviceCapabilities(rawValue: 1 << 3)

    public static let all: DeviceCapabilities = [.transfer, .castSend, .castReceive, .subtitles]

    public var descriptions: [String] {
        var result: [String] = []
        if contains(.transfer) { result.append("transfer") }
        if contains(.castSend) { result.append("cast_send") }
        if contains(.castReceive) { result.append("cast_receive") }
        if contains(.subtitles) { result.append("subtitles") }
        return result
    }

    public init(from descriptions: [String]) {
        var caps = DeviceCapabilities()
        for desc in descriptions {
            switch desc {
            case "transfer": caps.insert(.transfer)
            case "cast_send": caps.insert(.castSend)
            case "cast_receive": caps.insert(.castReceive)
            case "subtitles": caps.insert(.subtitles)
            default: break
            }
        }
        self = caps
    }
}

public struct DiscoveredDevice: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let platform: DevicePlatform
    public let capabilities: DeviceCapabilities
    public let protocolVersion: String
    public let host: String
    public let port: UInt16
    public var lastSeen: Date

    public init(
        id: String,
        name: String,
        platform: DevicePlatform,
        capabilities: DeviceCapabilities,
        protocolVersion: String,
        host: String,
        port: UInt16,
        lastSeen: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.platform = platform
        self.capabilities = capabilities
        self.protocolVersion = protocolVersion
        self.host = host
        self.port = port
        self.lastSeen = lastSeen
    }

    public static func == (lhs: DiscoveredDevice, rhs: DiscoveredDevice) -> Bool {
        lhs.id == rhs.id
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    public static func fromTXTRecord(_ txtRecord: [String: String], host: String, port: UInt16) -> DiscoveredDevice? {
        guard let id = txtRecord["id"],
              let name = txtRecord["name"],
              let platformStr = txtRecord["platform"],
              let platform = DevicePlatform(rawValue: platformStr) else {
            return nil
        }
        let caps = DeviceCapabilities(from: (txtRecord["caps"] ?? "").split(separator: ",").map(String.init))
        let version = txtRecord["version"] ?? "1.0.0"
        return DiscoveredDevice(
            id: id,
            name: name,
            platform: platform,
            capabilities: caps,
            protocolVersion: version,
            host: host,
            port: port
        )
    }

    public func toTXTRecord() -> [String: String] {
        [
            "id": id,
            "name": name,
            "platform": platform.rawValue,
            "version": protocolVersion,
            "caps": capabilities.descriptions.joined(separator: ","),
        ]
    }
}
