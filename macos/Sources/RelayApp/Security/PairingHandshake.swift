import Foundation
import CryptoKit
import Network
import RelayShared

enum PairingState: Equatable {
    case idle
    case waitingForPeer
    case showingCode(String)
    case confirmed
    case rejected
    case failed(String)

    static func == (lhs: PairingState, rhs: PairingState) -> Bool {
        switch (lhs, rhs) {
        case (.idle, .idle), (.waitingForPeer, .waitingForPeer),
             (.confirmed, .confirmed), (.rejected, .rejected):
            return true
        case (.showingCode(let a), .showingCode(let b)):
            return a == b
        case (.failed(let a), .failed(let b)):
            return a == b
        default:
            return false
        }
    }
}

struct PairingResult: Sendable {
    let remoteDeviceId: String
    let remoteDeviceName: String
    let remotePlatform: String
    let remotePublicKey: Data
    let remoteCertificate: Data
}

@MainActor
final class PairingHandshake: ObservableObject {
    @Published var state: PairingState = .idle
    @Published var confirmationCode: String = ""

    private let keyManager = KeyManager.shared
    private var localIdentity: KeyManager.DeviceIdentity?
    private var remotePublicKey: Data?
    private var remoteDeviceId: String?
    private var remoteDeviceName: String?
    private var remotePlatform: String?
    private var remoteCertificate: Data?
    private var timeoutTask: Task<Void, Never>?

    let timeoutSeconds: Int = 60

    func initiatePairing(with device: DiscoveredDevice) {
        state = .waitingForPeer
        remoteDeviceId = device.id
        remoteDeviceName = device.name
        remotePlatform = device.platform.rawValue

        do {
            localIdentity = try keyManager.loadOrCreateIdentity()
        } catch {
            state = .failed("Failed to load identity: \(error.localizedDescription)")
            return
        }

        startTimeout()
    }

    func receiveRemotePublicKey(_ publicKey: Data, certificate: Data) {
        guard let identity = localIdentity else {
            state = .failed("No local identity")
            return
        }

        remotePublicKey = publicKey
        remoteCertificate = certificate

        let code = KeyManager.deriveConfirmationCode(
            localPublicKey: identity.publicKeyData,
            remotePublicKey: publicKey
        )
        confirmationCode = code
        state = .showingCode(code)
    }

    func simulateIncomingPairing(
        deviceId: String,
        deviceName: String,
        platform: String,
        publicKey: Data,
        certificate: Data
    ) {
        remoteDeviceId = deviceId
        remoteDeviceName = deviceName
        remotePlatform = platform

        do {
            localIdentity = try keyManager.loadOrCreateIdentity()
        } catch {
            state = .failed("Failed to load identity: \(error.localizedDescription)")
            return
        }

        receiveRemotePublicKey(publicKey, certificate: certificate)
        startTimeout()
    }

    func acceptPairing() -> PairingResult? {
        cancelTimeout()

        guard let remoteKey = remotePublicKey,
              let deviceId = remoteDeviceId,
              let deviceName = remoteDeviceName,
              let platform = remotePlatform,
              let cert = remoteCertificate else {
            state = .failed("Missing pairing data")
            return nil
        }

        state = .confirmed
        return PairingResult(
            remoteDeviceId: deviceId,
            remoteDeviceName: deviceName,
            remotePlatform: platform,
            remotePublicKey: remoteKey,
            remoteCertificate: cert
        )
    }

    func rejectPairing() {
        cancelTimeout()
        state = .rejected
        cleanup()
    }

    func reset() {
        cancelTimeout()
        state = .idle
        cleanup()
    }

    private func cleanup() {
        remotePublicKey = nil
        remoteDeviceId = nil
        remoteDeviceName = nil
        remotePlatform = nil
        remoteCertificate = nil
        confirmationCode = ""
    }

    private func startTimeout() {
        cancelTimeout()
        timeoutTask = Task { [weak self, timeoutSeconds] in
            try? await Task.sleep(for: .seconds(timeoutSeconds))
            guard !Task.isCancelled else { return }
            self?.state = .failed("Pairing timed out")
            self?.cleanup()
        }
    }

    private func cancelTimeout() {
        timeoutTask?.cancel()
        timeoutTask = nil
    }
}
