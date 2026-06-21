import Foundation
import Network

enum ConnectionType: String, Sendable {
    case wifi
    case wired
    case cellular
    case none
}

@MainActor
final class NetworkMonitor: ObservableObject {
    @Published private(set) var currentType: ConnectionType = .none
    @Published private(set) var isConnected: Bool = false

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.relay.macos.networkmonitor")

    var isOnWiFi: Bool { currentType == .wifi }
    var isOnWired: Bool { currentType == .wired }

    func start() {
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                guard let self else { return }
                self.isConnected = path.status == .satisfied

                if path.usesInterfaceType(.wifi) {
                    self.currentType = .wifi
                } else if path.usesInterfaceType(.wiredEthernet) {
                    self.currentType = .wired
                } else if path.usesInterfaceType(.cellular) {
                    self.currentType = .cellular
                } else {
                    self.currentType = path.status == .satisfied ? .wired : .none
                }
            }
        }
        monitor.start(queue: queue)
    }

    func stop() {
        monitor.cancel()
    }
}
