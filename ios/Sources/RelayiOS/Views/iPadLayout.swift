import Foundation
#if canImport(SwiftUI)
import SwiftUI
#endif
import RelayShared

public enum AppTab: String, CaseIterable, Sendable {
    case devices = "Devices"
    case transfers = "Transfers"
    case cast = "Cast"
    case settings = "Settings"

    public var iconName: String {
        switch self {
        case .devices: return "wifi"
        case .transfers: return "arrow.left.arrow.right"
        case .cast: return "tv"
        case .settings: return "gear"
        }
    }
}

public struct LayoutMetrics: Sendable {
    public let isCompact: Bool
    public let isRegular: Bool
    public let sidebarWidth: CGFloat
    public let contentMinWidth: CGFloat
    public let padding: CGFloat
    public let cornerRadius: CGFloat

    public static let compact = LayoutMetrics(
        isCompact: true, isRegular: false,
        sidebarWidth: 0, contentMinWidth: 320,
        padding: 16, cornerRadius: 12
    )

    public static let regular = LayoutMetrics(
        isCompact: false, isRegular: true,
        sidebarWidth: 320, contentMinWidth: 500,
        padding: 20, cornerRadius: 16
    )

    public static func forWidth(_ width: CGFloat) -> LayoutMetrics {
        width >= 768 ? .regular : .compact
    }
}

public struct DeviceRow: Sendable {
    public let device: DiscoveredDevice
    public let isTrusted: Bool
    public let isConnected: Bool

    public init(device: DiscoveredDevice, isTrusted: Bool = false, isConnected: Bool = false) {
        self.device = device
        self.isTrusted = isTrusted
        self.isConnected = isConnected
    }

    public var platformIconName: String {
        switch device.platform {
        case .macOS: return "desktopcomputer"
        case .iOS: return "iphone"
        case .android: return "candybarphone"
        case .web: return "globe"
        }
    }

    public var statusText: String {
        if isConnected { return "Connected" }
        if isTrusted { return "Trusted" }
        return "Available"
    }

    public var accessibilityLabel: String {
        "\(device.name), \(device.platform.rawValue), \(statusText)"
    }
}

public final class NavigationState: @unchecked Sendable {
    public var selectedTab: AppTab = .devices
    public var selectedDeviceId: String?
    public var isPairingPresented: Bool = false
    public var isSettingsPresented: Bool = false
    public var isCastActive: Bool = false
    public var isTransferActive: Bool = false

    public var onTabChanged: ((AppTab) -> Void)?

    public init() {}

    public func selectTab(_ tab: AppTab) {
        selectedTab = tab
        onTabChanged?(tab)
    }

    public func selectDevice(_ deviceId: String) {
        selectedDeviceId = deviceId
    }

    public func clearSelection() {
        selectedDeviceId = nil
    }

    public func presentPairing() {
        isPairingPresented = true
    }

    public func dismissPairing() {
        isPairingPresented = false
    }
}

public struct AppStateSnapshot: Sendable {
    public let selectedTab: AppTab
    public let selectedDeviceId: String?
    public let discoveredDeviceCount: Int
    public let activeTransferCount: Int
    public let isCasting: Bool
    public let isReceivingCast: Bool

    public init(
        selectedTab: AppTab = .devices,
        selectedDeviceId: String? = nil,
        discoveredDeviceCount: Int = 0,
        activeTransferCount: Int = 0,
        isCasting: Bool = false,
        isReceivingCast: Bool = false
    ) {
        self.selectedTab = selectedTab
        self.selectedDeviceId = selectedDeviceId
        self.discoveredDeviceCount = discoveredDeviceCount
        self.activeTransferCount = activeTransferCount
        self.isCasting = isCasting
        self.isReceivingCast = isReceivingCast
    }

    private static let storageKey = "com.relay.ios.appState"

    public func save() {
        let dict: [String: Any] = [
            "selectedTab": selectedTab.rawValue,
            "selectedDeviceId": selectedDeviceId ?? ""
        ]
        UserDefaults.standard.set(dict, forKey: Self.storageKey)
    }

    public static func restore() -> AppStateSnapshot {
        guard let dict = UserDefaults.standard.dictionary(forKey: storageKey) else {
            return AppStateSnapshot()
        }
        let tabRaw = dict["selectedTab"] as? String ?? "Devices"
        let tab = AppTab(rawValue: tabRaw) ?? .devices
        let deviceId = dict["selectedDeviceId"] as? String
        return AppStateSnapshot(selectedTab: tab, selectedDeviceId: deviceId?.isEmpty == true ? nil : deviceId)
    }
}
