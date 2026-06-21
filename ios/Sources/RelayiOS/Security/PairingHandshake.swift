import Foundation
import CryptoKit
import Network
import RelayShared

public enum PairingState: Equatable, Sendable {
    case idle
    case waitingForPeer
    case showingCode(String)
    case confirmed
    case rejected
    case failed(String)

    public static func == (lhs: PairingState, rhs: PairingState) -> Bool {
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

public struct PairingResult: Sendable {
    public let remoteDeviceId: String
    public let remoteDeviceName: String
    public let remotePlatform: String
    public let remotePublicKey: Data
    public let remoteCertificate: Data

    public init(remoteDeviceId: String, remoteDeviceName: String, remotePlatform: String, remotePublicKey: Data, remoteCertificate: Data) {
        self.remoteDeviceId = remoteDeviceId
        self.remoteDeviceName = remoteDeviceName
        self.remotePlatform = remotePlatform
        self.remotePublicKey = remotePublicKey
        self.remoteCertificate = remoteCertificate
    }
}

public final class PairingHandshake: @unchecked Sendable {
    public private(set) var state: PairingState = .idle
    public private(set) var confirmationCode: String = ""
    public var onStateChanged: ((PairingState) -> Void)?

    private let keyManager = KeyManager.shared
    private var localIdentity: KeyManager.DeviceIdentity?
    private var remotePublicKey: Data?
    private var remoteDeviceId: String?
    private var remoteDeviceName: String?
    private var remotePlatform: String?
    private var remoteCertificate: Data?
    private var timeoutWorkItem: DispatchWorkItem?

    public let timeoutSeconds: Int = 60

    public init() {}

    public func initiatePairing(with device: DiscoveredDevice) {
        state = .waitingForPeer
        onStateChanged?(state)
        remoteDeviceId = device.id
        remoteDeviceName = device.name
        remotePlatform = device.platform.rawValue

        do {
            localIdentity = try keyManager.loadOrCreateIdentity()
        } catch {
            state = .failed("Failed to load identity: \(error.localizedDescription)")
            onStateChanged?(state)
            return
        }

        startTimeout()
    }

    public func receiveRemotePublicKey(_ publicKey: Data, certificate: Data) {
        guard let identity = localIdentity else {
            state = .failed("No local identity")
            onStateChanged?(state)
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
        onStateChanged?(state)
    }

    public func simulateIncomingPairing(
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
            onStateChanged?(state)
            return
        }

        receiveRemotePublicKey(publicKey, certificate: certificate)
        startTimeout()
    }

    public func acceptPairing() -> PairingResult? {
        cancelTimeout()

        guard let remoteKey = remotePublicKey,
              let deviceId = remoteDeviceId,
              let deviceName = remoteDeviceName,
              let platform = remotePlatform,
              let cert = remoteCertificate else {
            state = .failed("Missing pairing data")
            onStateChanged?(state)
            return nil
        }

        state = .confirmed
        onStateChanged?(state)
        return PairingResult(
            remoteDeviceId: deviceId,
            remoteDeviceName: deviceName,
            remotePlatform: platform,
            remotePublicKey: remoteKey,
            remoteCertificate: cert
        )
    }

    public func rejectPairing() {
        cancelTimeout()
        state = .rejected
        onStateChanged?(state)
        cleanup()
    }

    public func reset() {
        cancelTimeout()
        state = .idle
        onStateChanged?(state)
        cleanup()
    }

    public var localPublicKeyData: Data? {
        localIdentity?.publicKeyData
    }

    public var localCertificateData: Data? {
        localIdentity?.certificateData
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
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.state = .failed("Pairing timed out")
            self.onStateChanged?(self.state)
            self.cleanup()
        }
        timeoutWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(timeoutSeconds), execute: workItem)
    }

    private func cancelTimeout() {
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
    }
}
