import Foundation

public struct DeviceWidgetEntry: Codable, Sendable {
    public let date: Date
    public let pairedDeviceCount: Int
    public let discoveredDeviceCount: Int
    public let activeCastTarget: String?
    public let activeTransferCount: Int
    public let devices: [WidgetDevice]

    public init(
        date: Date = Date(),
        pairedDeviceCount: Int = 0,
        discoveredDeviceCount: Int = 0,
        activeCastTarget: String? = nil,
        activeTransferCount: Int = 0,
        devices: [WidgetDevice] = []
    ) {
        self.date = date
        self.pairedDeviceCount = pairedDeviceCount
        self.discoveredDeviceCount = discoveredDeviceCount
        self.activeCastTarget = activeCastTarget
        self.activeTransferCount = activeTransferCount
        self.devices = devices
    }

    public var statusSummary: String {
        if let target = activeCastTarget {
            return "Casting to \(target)"
        }
        if activeTransferCount > 0 {
            return "\(activeTransferCount) active transfer\(activeTransferCount == 1 ? "" : "s")"
        }
        if discoveredDeviceCount > 0 {
            return "\(discoveredDeviceCount) device\(discoveredDeviceCount == 1 ? "" : "s") nearby"
        }
        return "No devices found"
    }

    public static let placeholder = DeviceWidgetEntry(
        pairedDeviceCount: 2,
        discoveredDeviceCount: 3,
        devices: [
            WidgetDevice(name: "MacBook Pro", platform: "macos", isOnline: true),
            WidgetDevice(name: "Pixel 8", platform: "android", isOnline: true),
            WidgetDevice(name: "iPad Air", platform: "ios", isOnline: false),
        ]
    )
}

public struct WidgetDevice: Codable, Identifiable, Sendable {
    public var id: String { name }
    public let name: String
    public let platform: String
    public let isOnline: Bool

    public init(name: String, platform: String, isOnline: Bool) {
        self.name = name
        self.platform = platform
        self.isOnline = isOnline
    }

    public var platformIconName: String {
        switch platform {
        case "macos": return "desktopcomputer"
        case "ios": return "iphone"
        case "android": return "candybarphone"
        case "web": return "globe"
        default: return "questionmark.circle"
        }
    }
}

public final class WidgetDataProvider: @unchecked Sendable {
    public static let shared = WidgetDataProvider()

    private let appGroupId = "group.com.relay.ios"
    private let storageKey = "com.relay.ios.widgetData"

    private init() {}

    public func updateWidgetData(_ entry: DeviceWidgetEntry) {
        guard let defaults = UserDefaults(suiteName: appGroupId) else {
            UserDefaults.standard.set(encode(entry), forKey: storageKey)
            return
        }
        defaults.set(encode(entry), forKey: storageKey)
    }

    public func loadWidgetData() -> DeviceWidgetEntry {
        let defaults = UserDefaults(suiteName: appGroupId) ?? UserDefaults.standard
        guard let data = defaults.data(forKey: storageKey) else { return DeviceWidgetEntry() }
        return (try? JSONDecoder().decode(DeviceWidgetEntry.self, from: data)) ?? DeviceWidgetEntry()
    }

    private func encode(_ entry: DeviceWidgetEntry) -> Data? {
        try? JSONEncoder().encode(entry)
    }
}
