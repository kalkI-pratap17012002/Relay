import Foundation
import Network
import RelayShared

@MainActor
final class BonjourAdvertiser: ObservableObject {
    @Published private(set) var isAdvertising = false

    private var listener: NWListener?
    private let deviceId: String
    private let deviceName: String

    init(deviceId: String, deviceName: String) {
        self.deviceId = deviceId
        self.deviceName = deviceName
    }

    static func encodeServiceName(deviceId: String, platform: DevicePlatform, deviceName: String) -> String {
        let safeName = deviceName.replacingOccurrences(of: "|", with: "-")
        return "Relay|\(deviceId)|\(platform.rawValue)|\(safeName)"
    }

    static func decodeServiceName(_ serviceName: String) -> (deviceId: String, platform: DevicePlatform, deviceName: String)? {
        let parts = serviceName.split(separator: "|", maxSplits: 3).map(String.init)
        guard parts.count == 4,
              parts[0] == "Relay",
              let platform = DevicePlatform(rawValue: parts[2]) else {
            return nil
        }
        return (deviceId: parts[1], platform: platform, deviceName: parts[3])
    }

    func start() {
        guard !isAdvertising else { return }

        do {
            let listener = try NWListener(using: .tcp)
            self.listener = listener

            let serviceName = Self.encodeServiceName(deviceId: deviceId, platform: .macOS, deviceName: deviceName)

            let txtRecord = NWTXTRecord([
                "id": deviceId,
                "name": deviceName,
                "platform": DevicePlatform.macOS.rawValue,
                "version": RelayConstants.protocolVersion,
                "caps": DeviceCapabilities.all.descriptions.joined(separator: ","),
            ])

            listener.service = NWListener.Service(
                name: serviceName,
                type: RelayConstants.serviceType,
                txtRecord: txtRecord
            )

            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    self?.handleStateUpdate(state)
                }
            }

            listener.newConnectionHandler = { connection in
                connection.cancel()
            }

            listener.start(queue: .main)
            isAdvertising = true
        } catch {
            print("Failed to start Bonjour advertiser: \(error)")
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        isAdvertising = false
    }

    var advertisedPort: UInt16? {
        listener?.port?.rawValue
    }

    private func handleStateUpdate(_ state: NWListener.State) {
        switch state {
        case .ready:
            isAdvertising = true
        case .failed(let error):
            print("Bonjour advertiser failed: \(error)")
            isAdvertising = false
            Task {
                try? await Task.sleep(for: .seconds(2))
                start()
            }
        case .cancelled:
            isAdvertising = false
        default:
            break
        }
    }
}
