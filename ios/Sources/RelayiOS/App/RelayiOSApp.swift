import Foundation
import RelayShared

public enum RelayiOSApp {
    public static let appName = "Relay"
    public static let platform = DevicePlatform.iOS

    public static func deviceCapabilities() -> DeviceCapabilities {
        [.transfer, .castSend, .castReceive, .subtitles]
    }

    public static func deviceId() -> String {
        let key = "relay_device_id"
        if let existing = UserDefaults.standard.string(forKey: key) {
            return existing
        }
        let newId = UUID().uuidString
        UserDefaults.standard.set(newId, forKey: key)
        return newId
    }

    public static func deviceName() -> String {
        #if os(iOS)
        return UIDevice.current.name
        #else
        return Host.current().localizedName ?? "iOS Device"
        #endif
    }
}
