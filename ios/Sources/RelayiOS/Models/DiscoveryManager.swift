import Foundation
import Network
import RelayShared

public final class DiscoveryManager: @unchecked Sendable {
    public private(set) var devices: [DiscoveredDevice] = []
    public private(set) var isScanning = false
    public var onDevicesUpdated: (([DiscoveredDevice]) -> Void)?

    public let deviceId: String
    public let deviceName: String
    public let platform: DevicePlatform

    private var advertiser: BonjourAdvertiser?
    private var browser: BonjourBrowser?
    private var networkMonitor: NetworkMonitor?
    private var staleTimer: Timer?
    private let updateQueue = DispatchQueue(label: "relay.ios.discovery")

    public init(deviceId: String, deviceName: String, platform: DevicePlatform = .iOS) {
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.platform = platform
    }

    public func startDiscovery() {
        let adv = BonjourAdvertiser(deviceId: deviceId, deviceName: deviceName, platform: platform)
        self.advertiser = adv
        adv.start()

        let brw = BonjourBrowser(ownDeviceId: deviceId)
        self.browser = brw

        brw.onDevicesChanged = { [weak self] endpoints in
            self?.updateDeviceList(browser: brw)
        }

        brw.start()

        let monitor = NetworkMonitor()
        self.networkMonitor = monitor
        monitor.onStatusChange = { [weak self] connectionType, connected in
            self?.handleNetworkChange(connectionType: connectionType, connected: connected)
        }
        monitor.start()

        isScanning = true
        startStaleDeviceTimer()
    }

    public func stopDiscovery() {
        advertiser?.stop()
        browser?.stop()
        networkMonitor?.stop()
        staleTimer?.invalidate()
        staleTimer = nil
        isScanning = false
    }

    public func refresh() {
        stopDiscovery()
        devices = []
        onDevicesUpdated?([])
        startDiscovery()
    }

    public var isOnWiFi: Bool {
        networkMonitor?.isOnWiFi ?? false
    }

    private func updateDeviceList(browser: BonjourBrowser) {
        var updatedDevices: [DiscoveredDevice] = []

        for endpoint in browser.discoveredEndpoints {
            if let device = browser.parseDevice(from: endpoint) {
                updatedDevices.append(device)
            }
        }

        updateQueue.async { [weak self] in
            self?.devices = updatedDevices
            self?.onDevicesUpdated?(updatedDevices)
        }
    }

    private func handleNetworkChange(connectionType: NetworkMonitor.ConnectionType, connected: Bool) {
        if !connected || connectionType != .wifi {
            updateQueue.async { [weak self] in
                self?.devices = []
                self?.onDevicesUpdated?([])
            }
        } else if connected && connectionType == .wifi && !isScanning {
            refresh()
        }
    }

    private func startStaleDeviceTimer() {
        staleTimer = Timer.scheduledTimer(withTimeInterval: RelayConstants.discoveryRefreshInterval, repeats: true) { [weak self] _ in
            self?.removeStaleDevices()
        }
    }

    private func removeStaleDevices() {
        let cutoff = Date().addingTimeInterval(-RelayConstants.staleDeviceTimeout)
        updateQueue.async { [weak self] in
            guard let self else { return }
            let before = self.devices.count
            self.devices.removeAll { $0.lastSeen < cutoff }
            if self.devices.count != before {
                self.onDevicesUpdated?(self.devices)
            }
        }
    }
}
