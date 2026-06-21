import Foundation
import Security
import CryptoKit

public struct TrustedDevice: Identifiable, Codable, Sendable {
    public let id: String
    public let name: String
    public let platform: String
    public let publicKeyData: Data
    public let certificateData: Data
    public let pairedAt: Date

    public init(id: String, name: String, platform: String, publicKeyData: Data, certificateData: Data, pairedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.platform = platform
        self.publicKeyData = publicKeyData
        self.certificateData = certificateData
        self.pairedAt = pairedAt
    }

    public var pairedAtFormatted: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: pairedAt)
    }
}

public final class TrustStore: @unchecked Sendable {
    public private(set) var trustedDevices: [TrustedDevice] = []
    public var onDevicesChanged: (([TrustedDevice]) -> Void)?

    private let storageKey: String

    public init(storageKey: String = "com.relay.ios.trusteddevices") {
        self.storageKey = storageKey
        loadDevices()
    }

    public func addTrustedDevice(_ device: TrustedDevice) {
        trustedDevices.removeAll { $0.id == device.id }
        trustedDevices.append(device)
        saveDevices()
        onDevicesChanged?(trustedDevices)
    }

    public func removeTrustedDevice(id: String) {
        trustedDevices.removeAll { $0.id == id }
        saveDevices()
        onDevicesChanged?(trustedDevices)
    }

    public func isTrusted(deviceId: String) -> Bool {
        trustedDevices.contains { $0.id == deviceId }
    }

    public func trustedDevice(for deviceId: String) -> TrustedDevice? {
        trustedDevices.first { $0.id == deviceId }
    }

    public func verifyPublicKey(_ publicKeyData: Data, forDeviceId deviceId: String) -> Bool {
        guard let trusted = trustedDevice(for: deviceId) else { return false }
        return trusted.publicKeyData == publicKeyData
    }

    public func removeAll() {
        trustedDevices.removeAll()
        saveDevices()
        onDevicesChanged?(trustedDevices)
    }

    public var deviceCount: Int { trustedDevices.count }

    // MARK: - Persistence

    private func saveDevices() {
        do {
            let data = try JSONEncoder().encode(trustedDevices)
            UserDefaults.standard.set(data, forKey: storageKey)
        } catch {
            print("[TrustStore] Failed to save: \(error)")
        }
    }

    private func loadDevices() {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return }
        do {
            trustedDevices = try JSONDecoder().decode([TrustedDevice].self, from: data)
        } catch {
            print("[TrustStore] Failed to load: \(error)")
            trustedDevices = []
        }
    }
}
