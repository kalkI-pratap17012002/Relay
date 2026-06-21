import Foundation
import Network

public final class NetworkMonitor: @unchecked Sendable {
    public enum ConnectionType: String, Sendable {
        case wifi
        case cellular
        case wired
        case none
    }

    public private(set) var currentType: ConnectionType = .none
    public private(set) var isConnected = false
    public var onStatusChange: ((ConnectionType, Bool) -> Void)?

    private let monitor: NWPathMonitor
    private let queue = DispatchQueue(label: "relay.ios.network-monitor")

    public init() {
        self.monitor = NWPathMonitor()
    }

    public func start() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }

            let wasConnected = self.isConnected
            let oldType = self.currentType

            self.isConnected = path.status == .satisfied

            if path.usesInterfaceType(.wifi) {
                self.currentType = .wifi
            } else if path.usesInterfaceType(.cellular) {
                self.currentType = .cellular
            } else if path.usesInterfaceType(.wiredEthernet) {
                self.currentType = .wired
            } else {
                self.currentType = .none
            }

            if self.isConnected != wasConnected || self.currentType != oldType {
                self.onStatusChange?(self.currentType, self.isConnected)
            }
        }
        monitor.start(queue: queue)
    }

    public func stop() {
        monitor.cancel()
    }

    public var isOnWiFi: Bool {
        isConnected && currentType == .wifi
    }
}
