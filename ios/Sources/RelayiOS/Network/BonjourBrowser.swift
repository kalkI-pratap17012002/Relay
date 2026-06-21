import Foundation
import Network
import RelayShared

public final class BonjourBrowser: @unchecked Sendable {
    public private(set) var discoveredEndpoints: [NWBrowser.Result] = []
    public private(set) var isBrowsing = false
    public var onDevicesChanged: (([NWBrowser.Result]) -> Void)?

    private var browser: NWBrowser?
    private let ownDeviceId: String
    private let queue = DispatchQueue(label: "relay.ios.browser")

    public init(ownDeviceId: String) {
        self.ownDeviceId = ownDeviceId
    }

    public func start() {
        guard !isBrowsing else { return }

        let descriptor = NWBrowser.Descriptor.bonjour(
            type: RelayConstants.serviceType,
            domain: nil
        )
        let browser = NWBrowser(for: descriptor, using: .tcp)
        self.browser = browser

        browser.stateUpdateHandler = { [weak self] state in
            self?.handleStateUpdate(state)
        }

        browser.browseResultsChangedHandler = { [weak self] results, _ in
            self?.handleResultsChanged(results)
        }

        browser.start(queue: queue)
        isBrowsing = true
    }

    public func stop() {
        let b = browser
        browser = nil
        isBrowsing = false
        discoveredEndpoints = []
        onDevicesChanged?([])
        b?.cancel()
    }

    public func parseDevice(from result: NWBrowser.Result) -> DiscoveredDevice? {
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

        // Fall back to TXT record parsing (for macOS devices)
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
        guard browser != nil else { return }
        switch state {
        case .ready:
            isBrowsing = true
        case .failed(let error):
            print("[BonjourBrowser] Failed: \(error)")
            isBrowsing = false
            queue.asyncAfter(deadline: .now() + 2) { [weak self] in
                self?.start()
            }
        case .cancelled:
            isBrowsing = false
        default:
            break
        }
    }

    private func handleResultsChanged(_ results: Set<NWBrowser.Result>) {
        discoveredEndpoints = Array(results)
        onDevicesChanged?(discoveredEndpoints)
    }
}
