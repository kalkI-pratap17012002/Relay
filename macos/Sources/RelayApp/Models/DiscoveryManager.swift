import Foundation
import Combine
import RelayShared

@MainActor
final class DiscoveryManager: ObservableObject {
    @Published var devices: [DiscoveredDevice] = []
    @Published var selectedDeviceId: String?
    @Published private(set) var isScanning = false

    let deviceId: String
    let deviceName: String

    private var advertiser: BonjourAdvertiser?
    private var browser: BonjourBrowser?
    private var staleTimer: Timer?
    private var cancellables = Set<AnyCancellable>()

    var selectedDevice: DiscoveredDevice? {
        devices.first { $0.id == selectedDeviceId }
    }

    init() {
        self.deviceId = Self.loadOrCreateDeviceId()
        self.deviceName = Host.current().localizedName ?? "Mac"
        startDiscovery()
    }

    init(deviceId: String, deviceName: String) {
        self.deviceId = deviceId
        self.deviceName = deviceName
    }

    func startDiscovery() {
        let adv = BonjourAdvertiser(deviceId: deviceId, deviceName: deviceName)
        self.advertiser = adv
        adv.start()

        let brw = BonjourBrowser(ownDeviceId: deviceId)
        self.browser = brw
        brw.start()

        isScanning = true

        brw.$discoveredEndpoints
            .receive(on: DispatchQueue.main)
            .sink { [weak self] endpoints in
                self?.updateDeviceList(from: endpoints, browser: brw)
            }
            .store(in: &cancellables)

        startStaleDeviceTimer()
    }

    func stopDiscovery() {
        advertiser?.stop()
        browser?.stop()
        staleTimer?.invalidate()
        staleTimer = nil
        cancellables.removeAll()
        isScanning = false
    }

    func refresh() {
        stopDiscovery()
        devices = []
        startDiscovery()
    }

    private func updateDeviceList(from endpoints: [Any], browser: BonjourBrowser) {
        var updatedDevices: [DiscoveredDevice] = []

        for endpoint in browser.discoveredEndpoints {
            if var device = browser.parseDevice(from: endpoint) {
                if let existing = devices.first(where: { $0.id == device.id }) {
                    device = DiscoveredDevice(
                        id: device.id,
                        name: device.name,
                        platform: device.platform,
                        capabilities: device.capabilities,
                        protocolVersion: device.protocolVersion,
                        host: device.host,
                        port: device.port,
                        lastSeen: Date()
                    )
                    _ = existing // silence warning
                }
                updatedDevices.append(device)
            }
        }

        devices = updatedDevices
    }

    private func startStaleDeviceTimer() {
        staleTimer = Timer.scheduledTimer(withTimeInterval: RelayConstants.discoveryRefreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.removeStaleDevices()
            }
        }
    }

    private func removeStaleDevices() {
        let cutoff = Date().addingTimeInterval(-RelayConstants.staleDeviceTimeout)
        devices.removeAll { $0.lastSeen < cutoff }
    }

    private static func loadOrCreateDeviceId() -> String {
        let key = "relay_device_id"
        if let existing = UserDefaults.standard.string(forKey: key) {
            return existing
        }
        let newId = UUID().uuidString
        UserDefaults.standard.set(newId, forKey: key)
        return newId
    }
}
