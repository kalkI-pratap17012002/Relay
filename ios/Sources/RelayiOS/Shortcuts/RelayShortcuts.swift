import Foundation

public struct ShortcutDefinition: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let iconName: String
    public let action: ShortcutAction

    public enum ShortcutAction: String, Sendable {
        case castToDevice = "com.relay.ios.cast"
        case sendFile = "com.relay.ios.sendfile"
        case startDiscovery = "com.relay.ios.discover"
        case showDevices = "com.relay.ios.devices"
    }

    public init(id: String = UUID().uuidString, title: String, subtitle: String, iconName: String, action: ShortcutAction) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.iconName = iconName
        self.action = action
    }
}

public final class ShortcutManager: @unchecked Sendable {
    public static let shared = ShortcutManager()

    public private(set) var registeredShortcuts: [ShortcutDefinition] = []
    public var onShortcutInvoked: ((ShortcutDefinition, [String: String]) -> Void)?

    private init() {
        registerDefaultShortcuts()
    }

    public func registerDefaultShortcuts() {
        registeredShortcuts = [
            ShortcutDefinition(
                title: "Cast to Device",
                subtitle: "Start casting your screen to a paired device",
                iconName: "tv",
                action: .castToDevice
            ),
            ShortcutDefinition(
                title: "Send File",
                subtitle: "Send a file to a paired device",
                iconName: "arrow.up.doc",
                action: .sendFile
            ),
            ShortcutDefinition(
                title: "Discover Devices",
                subtitle: "Scan for nearby Relay devices",
                iconName: "wifi",
                action: .startDiscovery
            ),
            ShortcutDefinition(
                title: "Show Devices",
                subtitle: "View all discovered and paired devices",
                iconName: "laptopcomputer.and.iphone",
                action: .showDevices
            ),
        ]
    }

    public func handleShortcut(action: ShortcutDefinition.ShortcutAction, parameters: [String: String] = [:]) {
        guard let shortcut = registeredShortcuts.first(where: { $0.action == action }) else { return }
        onShortcutInvoked?(shortcut, parameters)
    }

    public func handleURL(_ url: URL) -> Bool {
        guard url.scheme == "relay" else { return false }
        let host = url.host ?? ""
        let params = parseQueryParameters(url)

        switch host {
        case "cast":
            handleShortcut(action: .castToDevice, parameters: params)
            return true
        case "send":
            handleShortcut(action: .sendFile, parameters: params)
            return true
        case "discover":
            handleShortcut(action: .startDiscovery)
            return true
        case "devices":
            handleShortcut(action: .showDevices)
            return true
        default:
            return false
        }
    }

    private func parseQueryParameters(_ url: URL) -> [String: String] {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = components.queryItems else { return [:] }
        var params: [String: String] = [:]
        for item in items {
            params[item.name] = item.value ?? ""
        }
        return params
    }

    public func donateShortcut(_ shortcut: ShortcutDefinition) {
        // In a full implementation, this would use INInteraction / AppIntents
    }
}

public struct HapticFeedback: Sendable {
    public enum FeedbackType: Sendable {
        case pairingSuccess
        case pairingFailed
        case transferComplete
        case transferFailed
        case castStarted
        case castStopped
        case buttonTap
        case selection
    }

    public static func play(_ type: FeedbackType) {
        #if os(iOS)
        switch type {
        case .pairingSuccess, .transferComplete:
            let generator = UINotificationFeedbackGenerator()
            generator.notificationOccurred(.success)
        case .pairingFailed, .transferFailed:
            let generator = UINotificationFeedbackGenerator()
            generator.notificationOccurred(.error)
        case .castStarted, .castStopped:
            let generator = UIImpactFeedbackGenerator(style: .medium)
            generator.impactOccurred()
        case .buttonTap:
            let generator = UIImpactFeedbackGenerator(style: .light)
            generator.impactOccurred()
        case .selection:
            let generator = UISelectionFeedbackGenerator()
            generator.selectionChanged()
        }
        #endif
    }
}

public struct AccessibilityHelper: Sendable {
    public static func deviceListLabel(for device: DeviceRow) -> String {
        device.accessibilityLabel
    }

    public static func transferProgressLabel(fileName: String, progress: Double) -> String {
        let pct = Int(progress * 100)
        return "Transfer of \(fileName), \(pct) percent complete"
    }

    public static func castStatusLabel(isCasting: Bool, deviceName: String?) -> String {
        if isCasting, let name = deviceName {
            return "Currently casting to \(name)"
        }
        return "Not casting"
    }

    public static func subtitleCueLabel(_ cue: SubtitleCue) -> String {
        "Subtitle: \(cue.text)"
    }
}
