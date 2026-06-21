import Foundation
import Network
import RelayShared

@MainActor
final class BonjourBrowser: ObservableObject {
    @Published private(set) var discoveredEndpoints: [NWBrowser.Result] = []
    @Published private(set) var isBrowsing = false

    private var browser: NWBrowser?
    private let ownDeviceId: String

    init(ownDeviceId: String) {
        self.ownDeviceId = ownDeviceId
    }

    func start() {
        guard !isBrowsing else { return }

        let descriptor = NWBrowser.Descriptor.bonjour(
            type: RelayConstants.serviceType,
            domain: nil
        )
        let browser = NWBrowser(for: descriptor, using: .tcp)
        self.browser = browser

        browser.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                self?.handleStateUpdate(state)
            }
        }

        browser.browseResultsChangedHandler = { [weak self] results, _ in
            Task { @MainActor in
                self?.handleResultsChanged(results)
            }
        }

        browser.start(queue: .main)
        isBrowsing = true
    }

    func stop() {
        browser?.cancel()
        browser = nil
        isBrowsing = false
        discoveredEndpoints = []
    }

    func parseDevice(from result: NWBrowser.Result) -> DiscoveredDevice? {
        guard case .service(let name, _, _, _) = result.endpoint else { return nil }

        // Try service name encoding first (cross-platform format)
        if let decoded = BonjourAdvertiser.decodeServiceName(name) {
            if decoded.deviceId == ownDeviceId { return nil }
            return DiscoveredDevice(
                id: decoded.deviceId,
                name: decoded.deviceName,
                platform: decoded.platform,
                capabilities: .all,
                protocolVersion: RelayConstants.protocolVersion,
                host: name,
                port: 0
            )
        }

        // Fall back to TXT record parsing
        if case .bonjour(let record) = result.metadata {
            let txtDict = parseTXTRecord(record)
            if txtDict["id"] == ownDeviceId { return nil }
            return DiscoveredDevice.fromTXTRecord(txtDict, host: name, port: 0)
        }

        return nil
    }

    private func parseTXTRecord(_ record: NWTXTRecord) -> [String: String] {
        var dict: [String: String] = [:]
        let knownKeys = ["id", "name", "platform", "version", "caps"]
        for key in knownKeys {
            if let entry = record.getEntry(for: key) {
                switch entry {
                case .string(let str):
                    dict[key] = str
                case .none, .empty, .data:
                    break
                @unknown default:
                    break
                }
            }
        }
        return dict
    }

    private func handleStateUpdate(_ state: NWBrowser.State) {
        switch state {
        case .ready:
            isBrowsing = true
        case .failed(let error):
            print("Bonjour browser failed: \(error)")
            isBrowsing = false
            Task {
                try? await Task.sleep(for: .seconds(2))
                start()
            }
        case .cancelled:
            isBrowsing = false
        default:
            break
        }
    }

    private func handleResultsChanged(_ results: Set<NWBrowser.Result>) {
        discoveredEndpoints = Array(results)
    }
}
