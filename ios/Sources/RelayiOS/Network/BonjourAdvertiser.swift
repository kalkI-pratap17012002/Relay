import Foundation
import Network
import RelayShared

public final class BonjourAdvertiser: @unchecked Sendable {
    public private(set) var isAdvertising = false
    public var onStateChange: ((Bool) -> Void)?

    private var listener: NWListener?
    private let deviceId: String
    private let deviceName: String
    private let platform: DevicePlatform
    private let capabilities: DeviceCapabilities
    private let queue = DispatchQueue(label: "relay.ios.advertiser")

    public init(deviceId: String, deviceName: String, platform: DevicePlatform = .iOS, capabilities: DeviceCapabilities = .all) {
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.platform = platform
        self.capabilities = capabilities
    }

    /// Encodes device metadata into the Bonjour service name.
    /// Format: "Relay|{id}|{platform}|{name}"
    /// NWBrowser doesn't reliably deliver TXT records, so we encode essentials in the name.
    public static func encodeServiceName(deviceId: String, platform: DevicePlatform, deviceName: String) -> String {
        let safeName = deviceName.replacingOccurrences(of: "|", with: "-")
        return "Relay|\(deviceId)|\(platform.rawValue)|\(safeName)"
    }

    public static func decodeServiceName(_ serviceName: String) -> (deviceId: String, platform: DevicePlatform, deviceName: String)? {
        let parts = serviceName.split(separator: "|", maxSplits: 3).map(String.init)
        guard parts.count == 4,
              parts[0] == "Relay",
              let platform = DevicePlatform(rawValue: parts[2]) else {
            return nil
        }
        return (deviceId: parts[1], platform: platform, deviceName: parts[3])
    }

    public func start() {
        guard !isAdvertising else { return }

        do {
            let listener = try NWListener(using: .tcp)
            self.listener = listener

            let serviceName = Self.encodeServiceName(deviceId: deviceId, platform: platform, deviceName: deviceName)

            let txtRecord = NWTXTRecord([
                "id": deviceId,
                "name": deviceName,
                "platform": platform.rawValue,
                "version": RelayConstants.protocolVersion,
                "caps": capabilities.descriptions.joined(separator: ","),
            ])

            listener.service = NWListener.Service(
                name: serviceName,
                type: RelayConstants.serviceType,
                txtRecord: txtRecord
            )

            listener.stateUpdateHandler = { [weak self] state in
                self?.handleStateUpdate(state)
            }

            listener.newConnectionHandler = { connection in
                connection.cancel()
            }

            listener.start(queue: queue)
            isAdvertising = true
            onStateChange?(true)
        } catch {
            print("[BonjourAdvertiser] Failed to start: \(error)")
        }
    }

    public func stop() {
        listener?.cancel()
        listener = nil
        isAdvertising = false
        onStateChange?(false)
    }

    public var advertisedPort: UInt16? {
        listener?.port?.rawValue
    }

    private func handleStateUpdate(_ state: NWListener.State) {
        switch state {
        case .ready:
            isAdvertising = true
            onStateChange?(true)
        case .failed(let error):
            print("[BonjourAdvertiser] Failed: \(error)")
            isAdvertising = false
            onStateChange?(false)
            queue.asyncAfter(deadline: .now() + 2) { [weak self] in
                self?.start()
            }
        case .cancelled:
            isAdvertising = false
            onStateChange?(false)
        default:
            break
        }
    }
}
