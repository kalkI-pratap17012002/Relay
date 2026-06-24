import XCTest
@testable import RelayShared

final class DeviceTests: XCTestCase {
    func testTXTRecordRoundTrip() {
        let device = DiscoveredDevice(
            id: "test-uuid-123",
            name: "My MacBook",
            platform: .macOS,
            capabilities: [.transfer, .castSend, .castReceive],
            protocolVersion: "1.0.0",
            host: "192.168.1.10",
            port: 8080
        )

        let txt = device.toTXTRecord()
        XCTAssertEqual(txt["id"], "test-uuid-123")
        XCTAssertEqual(txt["name"], "My MacBook")
        XCTAssertEqual(txt["platform"], "macos")
        XCTAssertEqual(txt["version"], "1.0.0")

        let caps = txt["caps"]!
        XCTAssertTrue(caps.contains("transfer"))
        XCTAssertTrue(caps.contains("cast_send"))
        XCTAssertTrue(caps.contains("cast_receive"))
        XCTAssertFalse(caps.contains("subtitles"))

        let restored = DiscoveredDevice.fromTXTRecord(txt, host: "192.168.1.10", port: 8080)
        XCTAssertNotNil(restored)
        XCTAssertEqual(restored!.id, device.id)
        XCTAssertEqual(restored!.name, device.name)
        XCTAssertEqual(restored!.platform, device.platform)
        XCTAssertEqual(restored!.capabilities, device.capabilities)
    }

    func testMissingFields() {
        let incomplete: [String: String] = ["name": "Test", "platform": "macos"]
        XCTAssertNil(DiscoveredDevice.fromTXTRecord(incomplete, host: "localhost", port: 80))

        let noName: [String: String] = ["id": "123", "platform": "macos"]
        XCTAssertNil(DiscoveredDevice.fromTXTRecord(noName, host: "localhost", port: 80))

        let badPlatform: [String: String] = ["id": "123", "name": "Test", "platform": "windows"]
        XCTAssertNil(DiscoveredDevice.fromTXTRecord(badPlatform, host: "localhost", port: 80))
    }

    func testCapabilitiesRoundTrip() {
        let caps: DeviceCapabilities = .all
        let descriptions = caps.descriptions
        XCTAssertEqual(descriptions.count, 4)

        let restored = DeviceCapabilities(from: descriptions)
        XCTAssertEqual(restored, caps)
    }

    func testEqualityById() {
        let a = DiscoveredDevice(id: "same", name: "A", platform: .macOS, capabilities: .all, protocolVersion: "1.0.0", host: "a", port: 1)
        let b = DiscoveredDevice(id: "same", name: "B", platform: .iOS, capabilities: .transfer, protocolVersion: "1.0.0", host: "b", port: 2)
        XCTAssertEqual(a, b)

        let c = DiscoveredDevice(id: "different", name: "A", platform: .macOS, capabilities: .all, protocolVersion: "1.0.0", host: "a", port: 1)
        XCTAssertNotEqual(a, c)
    }

    func testDefaultValues() {
        let txt: [String: String] = ["id": "123", "name": "Test", "platform": "android"]
        let device = DiscoveredDevice.fromTXTRecord(txt, host: "localhost", port: 80)
        XCTAssertNotNil(device)
        XCTAssertEqual(device!.protocolVersion, "1.0.0")
        XCTAssertTrue(device!.capabilities.isEmpty)
    }

    func testAllPlatforms() {
        for platform in [DevicePlatform.macOS, .iOS, .android, .web] {
            let txt: [String: String] = ["id": "test", "name": "Test", "platform": platform.rawValue]
            let device = DiscoveredDevice.fromTXTRecord(txt, host: "h", port: 1)
            XCTAssertNotNil(device)
            XCTAssertEqual(device!.platform, platform)
        }
    }

    func testEmptyCapabilities() {
        let caps = DeviceCapabilities()
        XCTAssertTrue(caps.isEmpty)
        XCTAssertTrue(caps.descriptions.isEmpty)

        let restored = DeviceCapabilities(from: [])
        XCTAssertTrue(restored.isEmpty)
    }

    func testRelayConstants() {
        XCTAssertEqual(RelayConstants.serviceType, "_relay._tcp")
        XCTAssertEqual(RelayConstants.protocolVersion, "1.0.0")
        XCTAssertEqual(RelayConstants.chunkSize, 1_048_576)
        XCTAssertTrue(RelayConstants.staleDeviceTimeout > 0)
    }
}
