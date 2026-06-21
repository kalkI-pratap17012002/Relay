import XCTest
@testable import RelayApp
@testable import RelayShared

final class DiscoveryManagerTests: XCTestCase {
    @MainActor
    func testInitialization() {
        let manager = DiscoveryManager(deviceId: "test-id", deviceName: "Test Mac")
        XCTAssertEqual(manager.deviceId, "test-id")
        XCTAssertEqual(manager.deviceName, "Test Mac")
        XCTAssertTrue(manager.devices.isEmpty)
        XCTAssertNil(manager.selectedDevice)
    }

    @MainActor
    func testSelectedDevice() {
        let manager = DiscoveryManager(deviceId: "self", deviceName: "Self")
        let device = DiscoveredDevice(
            id: "peer-1",
            name: "iPhone",
            platform: .iOS,
            capabilities: .all,
            protocolVersion: "1.0.0",
            host: "192.168.1.5",
            port: 9090
        )
        manager.devices = [device]
        manager.selectedDeviceId = "peer-1"
        XCTAssertEqual(manager.selectedDevice?.name, "iPhone")

        manager.selectedDeviceId = "nonexistent"
        XCTAssertNil(manager.selectedDevice)
    }

    @MainActor
    func testDeviceListUpdate() {
        let manager = DiscoveryManager(deviceId: "self", deviceName: "Self")
        let d1 = DiscoveredDevice(id: "a", name: "A", platform: .macOS, capabilities: .transfer, protocolVersion: "1.0.0", host: "h1", port: 1)
        let d2 = DiscoveredDevice(id: "b", name: "B", platform: .android, capabilities: .all, protocolVersion: "1.0.0", host: "h2", port: 2)

        manager.devices = [d1, d2]
        XCTAssertEqual(manager.devices.count, 2)

        manager.devices.removeAll { $0.id == "a" }
        XCTAssertEqual(manager.devices.count, 1)
        XCTAssertEqual(manager.devices.first?.name, "B")
    }

    @MainActor
    func testRefreshClearsDevices() {
        let manager = DiscoveryManager(deviceId: "self", deviceName: "Self")
        let device = DiscoveredDevice(id: "a", name: "A", platform: .web, capabilities: .transfer, protocolVersion: "1.0.0", host: "h", port: 1)
        manager.devices = [device]
        XCTAssertEqual(manager.devices.count, 1)

        manager.refresh()
        XCTAssertTrue(manager.devices.isEmpty)
    }

    @MainActor
    func testStopDiscoverySetsNotScanning() {
        let manager = DiscoveryManager(deviceId: "self", deviceName: "Self")
        manager.stopDiscovery()
        XCTAssertFalse(manager.isScanning)
    }
}
