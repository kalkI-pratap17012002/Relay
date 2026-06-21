import Foundation
import Security
import CryptoKit

struct TrustedDevice: Identifiable, Codable, Sendable {
    let id: String
    let name: String
    let platform: String
    let publicKeyData: Data
    let certificateData: Data
    let pairedAt: Date

    var pairedAtFormatted: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: pairedAt)
    }
}

@MainActor
final class TrustStore: ObservableObject {
    @Published private(set) var trustedDevices: [TrustedDevice] = []

    private let storageKey = "com.relay.trusteddevices"

    init() {
        loadDevices()
    }

    func addTrustedDevice(_ device: TrustedDevice) {
        trustedDevices.removeAll { $0.id == device.id }
        trustedDevices.append(device)
        saveDevices()
    }

    func removeTrustedDevice(id: String) {
        trustedDevices.removeAll { $0.id == id }
        saveDevices()
    }

    func isTrusted(deviceId: String) -> Bool {
        trustedDevices.contains { $0.id == deviceId }
    }

    func trustedDevice(for deviceId: String) -> TrustedDevice? {
        trustedDevices.first { $0.id == deviceId }
    }

    func verifyPublicKey(_ publicKeyData: Data, forDeviceId deviceId: String) -> Bool {
        guard let trusted = trustedDevice(for: deviceId) else { return false }
        return trusted.publicKeyData == publicKeyData
    }

    func removeAll() {
        trustedDevices.removeAll()
        saveDevices()
    }

    // MARK: - Persistence

    private func saveDevices() {
        do {
            let data = try JSONEncoder().encode(trustedDevices)
            UserDefaults.standard.set(data, forKey: storageKey)
        } catch {
            print("Failed to save trusted devices: \(error)")
        }
    }

    private func loadDevices() {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return }
        do {
            trustedDevices = try JSONDecoder().decode([TrustedDevice].self, from: data)
        } catch {
            print("Failed to load trusted devices: \(error)")
            trustedDevices = []
        }
    }
}
