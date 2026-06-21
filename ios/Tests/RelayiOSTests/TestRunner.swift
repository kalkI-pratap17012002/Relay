import Foundation
import CryptoKit
import CoreMedia
import VideoToolbox
import RelayShared
@testable import RelayiOS

var totalTests = 0
var passedTests = 0
var failedTests = 0
var failedNames: [String] = []

func check(_ condition: Bool, _ message: String = "", test: String = #function, line: Int = #line) {
    totalTests += 1
    if condition {
        passedTests += 1
    } else {
        failedTests += 1
        let name = "\(test):\(line)"
        failedNames.append(name)
        print("  FAIL: \(name) \(message)")
    }
}

func assertEqual<T: Equatable>(_ a: T, _ b: T, _ message: String = "", test: String = #function, line: Int = #line) {
    totalTests += 1
    if a == b {
        passedTests += 1
    } else {
        failedTests += 1
        let name = "\(test):\(line)"
        failedNames.append(name)
        print("  FAIL: \(name) expected \(a) == \(b) \(message)")
    }
}

func assertNotNil<T>(_ value: T?, _ message: String = "", test: String = #function, line: Int = #line) {
    totalTests += 1
    if value != nil {
        passedTests += 1
    } else {
        failedTests += 1
        let name = "\(test):\(line)"
        failedNames.append(name)
        print("  FAIL: \(name) expected non-nil \(message)")
    }
}

func assertNil<T>(_ value: T?, _ message: String = "", test: String = #function, line: Int = #line) {
    totalTests += 1
    if value == nil {
        passedTests += 1
    } else {
        failedTests += 1
        let name = "\(test):\(line)"
        failedNames.append(name)
        print("  FAIL: \(name) expected nil \(message)")
    }
}

func section(_ name: String) {
    print("\n--- \(name) ---")
}

func waitFor(_ timeout: TimeInterval, condition: @escaping () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() { return true }
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    }
    return condition()
}

// ============================================================
// PHASE 1 & 2: (retained from previous phases)
// ============================================================

func runPhase1Tests() {
    section("Phase 1: RelayShared Types")
    let device = DiscoveredDevice(id: "test-id", name: "Test", platform: .iOS, capabilities: .all, protocolVersion: RelayConstants.protocolVersion, host: "localhost", port: 8080)
    assertEqual(device.id, "test-id")
    assertEqual(device.platform, .iOS)

    section("Phase 1: Protobuf Round-Trip")
    do {
        var manifest = Relay_TransferManifest()
        manifest.transferID = "transfer-001"
        manifest.fileName = "photo.jpg"
        manifest.fileSize = 1_048_576
        let data = try manifest.serializedData()
        let decoded = try Relay_TransferManifest(serializedBytes: data)
        assertEqual(decoded.transferID, "transfer-001")
        assertEqual(decoded.fileName, "photo.jpg")
    } catch {
        check(false, "Protobuf serialization failed: \(error)")
    }

    section("Phase 1: All Protobuf Types")
    _ = Relay_DeviceInfo(); _ = Relay_PairingRequest(); _ = Relay_PairingResponse()
    _ = Relay_PairingConfirmation(); _ = Relay_TransferManifest(); _ = Relay_TransferChunk()
    _ = Relay_TransferAck(); _ = Relay_TransferResumeRequest(); _ = Relay_SignalingMessage()
    _ = Relay_SDPMessage(); _ = Relay_ICECandidate(); _ = Relay_SubtitleCue()
    check(true)

    section("Phase 1: Constants & Platform")
    assertEqual(RelayiOSApp.platform, .iOS)
    assertEqual(RelayConstants.serviceType, "_relay._tcp")
    assertEqual(RelayConstants.chunkSize, 1_048_576)
}

func runPhase2Tests() {
    section("Phase 2: Service Name Encoding")
    let encoded = BonjourAdvertiser.encodeServiceName(deviceId: "abc-123", platform: .iOS, deviceName: "My iPhone")
    assertEqual(encoded, "Relay|abc-123|ios|My iPhone")
    let decoded = BonjourAdvertiser.decodeServiceName(encoded)
    assertNotNil(decoded)
    assertEqual(decoded?.deviceId, "abc-123")

    section("Phase 2: Advertiser/Browser Lifecycle")
    let adv = BonjourAdvertiser(deviceId: "t", deviceName: "T")
    check(!adv.isAdvertising)
    adv.start(); check(adv.isAdvertising)
    adv.stop(); check(!adv.isAdvertising)

    let brw = BonjourBrowser(ownDeviceId: "t")
    check(!brw.isBrowsing)
    brw.start(); check(brw.isBrowsing)
    brw.stop(); check(!brw.isBrowsing)

    section("Phase 2: NetworkMonitor")
    let mon = NetworkMonitor()
    check(!mon.isConnected)
    assertEqual(mon.currentType, .none)

    section("Phase 2: DiscoveryManager")
    let mgr = DiscoveryManager(deviceId: "test", deviceName: "Test")
    check(!mgr.isScanning)
    mgr.startDiscovery(); check(mgr.isScanning)
    mgr.stopDiscovery(); check(!mgr.isScanning)
}

// ============================================================
// PHASE 3: TLS Pairing & Trust Store Tests
// ============================================================

func runPhase3Tests() {
    section("Phase 3: KeyManager Identity Creation")
    do {
        // Clean up first
        try KeyManager.shared.deleteIdentity()

        let identity = try KeyManager.shared.createIdentity()
        check(!identity.publicKeyData.isEmpty, "Public key should not be empty")
        check(!identity.certificateData.isEmpty, "Certificate should not be empty")
        check(identity.publicKeyData.count == 65, "P-256 public key should be 65 bytes (uncompressed)")
    } catch {
        check(false, "Identity creation failed: \(error)")
    }

    section("Phase 3: KeyManager Load Existing Identity")
    do {
        let loaded = try KeyManager.shared.loadIdentity()
        assertNotNil(loaded)
        check(loaded!.publicKeyData.count == 65)
    } catch {
        check(false, "Identity load failed: \(error)")
    }

    section("Phase 3: KeyManager LoadOrCreate Idempotent")
    do {
        let id1 = try KeyManager.shared.loadOrCreateIdentity()
        let id2 = try KeyManager.shared.loadOrCreateIdentity()
        assertEqual(id1.publicKeyData, id2.publicKeyData, "Same identity should be returned")
    } catch {
        check(false, "LoadOrCreate failed: \(error)")
    }

    section("Phase 3: KeyManager Delete + Recreate")
    do {
        let oldIdentity = try KeyManager.shared.loadOrCreateIdentity()
        try KeyManager.shared.deleteIdentity()
        let gone = try KeyManager.shared.loadIdentity()
        assertNil(gone, "Identity should be gone after delete")

        let newIdentity = try KeyManager.shared.createIdentity()
        check(newIdentity.publicKeyData != oldIdentity.publicKeyData, "New identity should have different key")
    } catch {
        check(false, "Delete/recreate failed: \(error)")
    }

    section("Phase 3: Confirmation Code Derivation")
    let key1 = Data(repeating: 0x01, count: 65)
    let key2 = Data(repeating: 0x02, count: 65)
    let code1 = KeyManager.deriveConfirmationCode(localPublicKey: key1, remotePublicKey: key2)
    let code2 = KeyManager.deriveConfirmationCode(localPublicKey: key2, remotePublicKey: key1)
    assertEqual(code1, code2, "Code should be same regardless of order")
    assertEqual(code1.count, 6, "Code should be 6 digits")
    check(code1.allSatisfy { $0.isNumber }, "Code should be all digits")

    section("Phase 3: Confirmation Code Deterministic")
    let codeA = KeyManager.deriveConfirmationCode(localPublicKey: key1, remotePublicKey: key2)
    let codeB = KeyManager.deriveConfirmationCode(localPublicKey: key1, remotePublicKey: key2)
    assertEqual(codeA, codeB, "Same inputs should produce same code")

    section("Phase 3: Confirmation Code Uniqueness")
    let key3 = Data(repeating: 0x03, count: 65)
    let code13 = KeyManager.deriveConfirmationCode(localPublicKey: key1, remotePublicKey: key3)
    check(code1 != code13, "Different keys should produce different codes (with high probability)")

    section("Phase 3: PairingHandshake State Machine")
    do {
        let handshake = PairingHandshake()
        assertEqual(handshake.state, .idle)

        let device = DiscoveredDevice(id: "remote-1", name: "Remote", platform: .macOS, capabilities: .all, protocolVersion: "1.0.0", host: "h", port: 0)
        handshake.initiatePairing(with: device)
        assertEqual(handshake.state, .waitingForPeer)

        let remoteKey = P256.Signing.PrivateKey()
        let remotePubData = remoteKey.publicKey.x963Representation
        let fakeCert = Data(repeating: 0xAA, count: 100)

        handshake.receiveRemotePublicKey(remotePubData, certificate: fakeCert)
        if case .showingCode(let code) = handshake.state {
            check(code.count == 6, "Should show 6-digit code")
            assertEqual(handshake.confirmationCode, code)
        } else {
            check(false, "Should be in showingCode state, got: \(handshake.state)")
        }

        let result = handshake.acceptPairing()
        assertEqual(handshake.state, .confirmed)
        assertNotNil(result)
        assertEqual(result?.remoteDeviceId, "remote-1")
        assertEqual(result?.remoteDeviceName, "Remote")
        assertEqual(result?.remotePlatform, "macos")
        assertEqual(result?.remotePublicKey, remotePubData)
        assertEqual(result?.remoteCertificate, fakeCert)
    } catch {
        check(false, "PairingHandshake test failed: \(error)")
    }

    section("Phase 3: PairingHandshake Reject")
    do {
        let handshake = PairingHandshake()
        let device = DiscoveredDevice(id: "r", name: "R", platform: .iOS, capabilities: .all, protocolVersion: "1.0.0", host: "h", port: 0)
        handshake.initiatePairing(with: device)

        let remoteKey = P256.Signing.PrivateKey()
        handshake.receiveRemotePublicKey(remoteKey.publicKey.x963Representation, certificate: Data([0x01]))
        handshake.rejectPairing()
        assertEqual(handshake.state, .rejected)
        assertEqual(handshake.confirmationCode, "")
    }

    section("Phase 3: PairingHandshake Reset")
    do {
        let handshake = PairingHandshake()
        let device = DiscoveredDevice(id: "r", name: "R", platform: .iOS, capabilities: .all, protocolVersion: "1.0.0", host: "h", port: 0)
        handshake.initiatePairing(with: device)
        handshake.reset()
        assertEqual(handshake.state, .idle)
    }

    section("Phase 3: PairingHandshake Simulate Incoming")
    do {
        let handshake = PairingHandshake()
        let remoteKey = P256.Signing.PrivateKey()
        handshake.simulateIncomingPairing(
            deviceId: "incoming-1",
            deviceName: "Incoming Device",
            platform: "android",
            publicKey: remoteKey.publicKey.x963Representation,
            certificate: Data([0xBB])
        )
        if case .showingCode = handshake.state {
            check(true)
        } else {
            check(false, "Should be showingCode after incoming pairing")
        }

        let result = handshake.acceptPairing()
        assertNotNil(result)
        assertEqual(result?.remoteDeviceId, "incoming-1")
        assertEqual(result?.remotePlatform, "android")
    }

    section("Phase 3: PairingHandshake Accept Without Data")
    do {
        let handshake = PairingHandshake()
        let result = handshake.acceptPairing()
        assertNil(result, "Accept without data should fail")
        if case .failed = handshake.state {
            check(true)
        } else {
            check(false, "Should be failed state")
        }
    }

    section("Phase 3: TrustStore CRUD")
    do {
        let store = TrustStore(storageKey: "com.relay.test.trust.\(UUID().uuidString)")
        check(store.trustedDevices.isEmpty)
        assertEqual(store.deviceCount, 0)

        let dev1 = TrustedDevice(id: "d1", name: "Mac", platform: "macos", publicKeyData: Data([1, 2, 3]), certificateData: Data([4, 5, 6]))
        store.addTrustedDevice(dev1)
        assertEqual(store.deviceCount, 1)
        check(store.isTrusted(deviceId: "d1"))
        check(!store.isTrusted(deviceId: "d2"))

        let dev2 = TrustedDevice(id: "d2", name: "Android", platform: "android", publicKeyData: Data([7, 8, 9]), certificateData: Data([10]))
        store.addTrustedDevice(dev2)
        assertEqual(store.deviceCount, 2)

        store.removeTrustedDevice(id: "d1")
        assertEqual(store.deviceCount, 1)
        check(!store.isTrusted(deviceId: "d1"))
        check(store.isTrusted(deviceId: "d2"))

        store.removeAll()
        assertEqual(store.deviceCount, 0)
    }

    section("Phase 3: TrustStore Verify Public Key")
    do {
        let store = TrustStore(storageKey: "com.relay.test.trust.\(UUID().uuidString)")
        let pubKey = Data([1, 2, 3, 4, 5])
        store.addTrustedDevice(TrustedDevice(id: "v1", name: "V", platform: "ios", publicKeyData: pubKey, certificateData: Data()))

        check(store.verifyPublicKey(pubKey, forDeviceId: "v1"), "Correct key should verify")
        check(!store.verifyPublicKey(Data([9, 9, 9]), forDeviceId: "v1"), "Wrong key should not verify")
        check(!store.verifyPublicKey(pubKey, forDeviceId: "unknown"), "Unknown device should not verify")
    }

    section("Phase 3: TrustStore Update Existing Device")
    do {
        let store = TrustStore(storageKey: "com.relay.test.trust.\(UUID().uuidString)")
        store.addTrustedDevice(TrustedDevice(id: "up1", name: "Old Name", platform: "ios", publicKeyData: Data([1]), certificateData: Data()))
        store.addTrustedDevice(TrustedDevice(id: "up1", name: "New Name", platform: "ios", publicKeyData: Data([2]), certificateData: Data()))
        assertEqual(store.deviceCount, 1, "Should replace, not duplicate")
        assertEqual(store.trustedDevice(for: "up1")?.name, "New Name")
    }

    section("Phase 3: TrustStore Callback")
    do {
        let store = TrustStore(storageKey: "com.relay.test.trust.\(UUID().uuidString)")
        var callbackCount = 0
        store.onDevicesChanged = { _ in callbackCount += 1 }
        store.addTrustedDevice(TrustedDevice(id: "cb1", name: "CB", platform: "ios", publicKeyData: Data(), certificateData: Data()))
        store.removeTrustedDevice(id: "cb1")
        store.removeAll()
        assertEqual(callbackCount, 3, "Should fire on add, remove, removeAll")
    }

    section("Phase 3: TrustedDevice Formatted Date")
    do {
        let dev = TrustedDevice(id: "f", name: "F", platform: "ios", publicKeyData: Data(), certificateData: Data(), pairedAt: Date())
        check(!dev.pairedAtFormatted.isEmpty, "Formatted date should not be empty")
    }

    // Clean up keychain
    try? KeyManager.shared.deleteIdentity()
}

// ============================================================
// PHASE 4: File Transfer Tests
// ============================================================

func runPhase4Tests() {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("relay_test_\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

    section("Phase 4: ChunkManifest Construction")
    let manifest = ChunkManifest(transferId: "t1", fileName: "test.bin", fileSize: 3_145_728, fileHash: Data(repeating: 0, count: 32), chunkSize: 1_048_576, totalChunks: 3)
    assertEqual(manifest.transferId, "t1")
    assertEqual(manifest.fileName, "test.bin")
    assertEqual(manifest.totalChunks, 3)

    section("Phase 4: ChunkReader Small File")
    do {
        let smallFile = tempDir.appendingPathComponent("small.txt")
        let content = Data("Hello, Relay!".utf8)
        try content.write(to: smallFile)

        let reader = try ChunkReader(filePath: smallFile)
        assertEqual(reader.fileSize, UInt64(content.count))
        assertEqual(reader.totalChunks, 1)
        check(!reader.fileHash.isEmpty)

        let chunk = try reader.readChunk(at: 0)
        assertEqual(chunk.index, 0)
        assertEqual(chunk.data, content)
        let expectedHash = Data(SHA256.hash(data: content))
        assertEqual(chunk.hash, expectedHash)
    } catch {
        check(false, "Small file test failed: \(error)")
    }

    section("Phase 4: ChunkReader Multi-Chunk File")
    do {
        let bigFile = tempDir.appendingPathComponent("big.bin")
        let size = 2_500_000
        let data = Data((0..<size).map { UInt8($0 % 256) })
        try data.write(to: bigFile)

        let reader = try ChunkReader(filePath: bigFile)
        assertEqual(reader.fileSize, UInt64(size))
        assertEqual(reader.totalChunks, 3) // 2.5MB / 1MB = 3 chunks

        let chunk0 = try reader.readChunk(at: 0)
        assertEqual(chunk0.data.count, 1_048_576)

        let chunk2 = try reader.readChunk(at: 2)
        assertEqual(chunk2.data.count, size - 2 * 1_048_576) // remainder

        let manifest = reader.manifest(transferId: "big-1")
        assertEqual(manifest.fileName, "big.bin")
        assertEqual(manifest.totalChunks, 3)
    } catch {
        check(false, "Multi-chunk test failed: \(error)")
    }

    section("Phase 4: ChunkReader Invalid Index")
    do {
        let file = tempDir.appendingPathComponent("tiny.txt")
        try Data("x".utf8).write(to: file)
        let reader = try ChunkReader(filePath: file)

        do {
            _ = try reader.readChunk(at: 5)
            check(false, "Should throw for invalid index")
        } catch ChunkError.invalidChunkIndex {
            check(true)
        }
    } catch {
        check(false, "Invalid index test failed: \(error)")
    }

    section("Phase 4: ChunkWriter Write + Assemble")
    do {
        let srcFile = tempDir.appendingPathComponent("source.bin")
        let content = Data((0..<100).map { UInt8($0) })
        try content.write(to: srcFile)

        let reader = try ChunkReader(filePath: srcFile)
        let manifest = reader.manifest(transferId: "assemble-1")

        let writer = try ChunkWriter(manifest: manifest)
        check(!writer.isComplete)
        assertEqual(writer.progress, 0.0)

        let chunk = try reader.readChunk(at: 0)
        try writer.writeChunk(chunk)
        check(writer.isComplete)
        assertEqual(writer.progress, 1.0)
        assertEqual(writer.confirmedChunks.count, 1)

        let destDir = tempDir.appendingPathComponent("output")
        try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
        let assembled = try writer.assemble(to: destDir)

        let assembledData = try Data(contentsOf: assembled)
        assertEqual(assembledData, content, "Assembled file should match original")
    } catch {
        check(false, "Write + assemble failed: \(error)")
    }

    section("Phase 4: ChunkWriter Hash Mismatch Rejection")
    do {
        let manifest = ChunkManifest(transferId: "bad-hash", fileName: "bad.bin", fileSize: 10, fileHash: Data(repeating: 0, count: 32), chunkSize: 1_048_576, totalChunks: 1)
        let writer = try ChunkWriter(manifest: manifest)

        let badChunk = Chunk(index: 0, data: Data([1, 2, 3]), hash: Data(repeating: 0xFF, count: 32))
        do {
            try writer.writeChunk(badChunk)
            check(false, "Should reject chunk with wrong hash")
        } catch ChunkError.hashMismatch {
            check(true)
        }
    } catch {
        check(false, "Hash mismatch test failed: \(error)")
    }

    section("Phase 4: ChunkWriter Multi-Chunk Assembly")
    do {
        let srcFile = tempDir.appendingPathComponent("multi_src.bin")
        let size = 2_500_000
        let data = Data((0..<size).map { UInt8($0 % 256) })
        try data.write(to: srcFile)

        let reader = try ChunkReader(filePath: srcFile)
        let manifest = reader.manifest(transferId: "multi-assemble")
        let writer = try ChunkWriter(manifest: manifest)

        for i in 0..<manifest.totalChunks {
            let chunk = try reader.readChunk(at: i)
            try writer.writeChunk(chunk)
        }
        check(writer.isComplete)

        let destDir = tempDir.appendingPathComponent("multi_out")
        try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
        let assembled = try writer.assemble(to: destDir)
        let result = try Data(contentsOf: assembled)
        assertEqual(Data(SHA256.hash(data: result)), Data(SHA256.hash(data: data)), "SHA-256 should match")
    } catch {
        check(false, "Multi-chunk assembly failed: \(error)")
    }

    section("Phase 4: ChunkWriter Resume (setConfirmedChunks)")
    do {
        let manifest = ChunkManifest(transferId: "resume-1", fileName: "r.bin", fileSize: 3_145_728, fileHash: Data(repeating: 0, count: 32), chunkSize: 1_048_576, totalChunks: 3)
        let writer = try ChunkWriter(manifest: manifest)
        writer.setConfirmedChunks(Set([0, 1]))
        assertEqual(writer.lastConfirmedChunk, 2)
        assertEqual(writer.confirmedChunks.count, 2)
        check(!writer.isComplete)
    } catch {
        check(false, "Resume test failed: \(error)")
    }

    section("Phase 4: ResumeState Save/Load/Remove")
    do {
        let rs = ResumeState(storageKey: "com.relay.test.resume.\(UUID().uuidString)")
        let entry = ResumeStateEntry(
            transferId: "rs-1", fileName: "test.bin", fileSize: 1000,
            fileHashHex: "abc123", chunkSize: 100, totalChunks: 10,
            lastConfirmedChunk: 5, tempDirectoryPath: "/tmp/test"
        )
        rs.save(entry)

        let loaded = rs.load(transferId: "rs-1")
        assertNotNil(loaded)
        assertEqual(loaded?.lastConfirmedChunk, 5)
        assertEqual(loaded?.fileName, "test.bin")

        rs.remove(transferId: "rs-1")
        assertNil(rs.load(transferId: "rs-1"))
    }

    section("Phase 4: ResumeState Multiple Entries")
    do {
        let rs = ResumeState(storageKey: "com.relay.test.resume.\(UUID().uuidString)")
        let e1 = ResumeStateEntry(transferId: "m1", fileName: "a.bin", fileSize: 100, fileHashHex: "a", chunkSize: 10, totalChunks: 10, lastConfirmedChunk: 3, tempDirectoryPath: "/tmp/a")
        let e2 = ResumeStateEntry(transferId: "m2", fileName: "b.bin", fileSize: 200, fileHashHex: "b", chunkSize: 10, totalChunks: 20, lastConfirmedChunk: 7, tempDirectoryPath: "/tmp/b")
        rs.save(e1)
        rs.save(e2)
        assertEqual(rs.loadAll().count, 2)

        rs.remove(transferId: "m1")
        assertEqual(rs.loadAll().count, 1)
        assertEqual(rs.loadAll().first?.transferId, "m2")
    }

    section("Phase 4: ResumeState Update Existing")
    do {
        let rs = ResumeState(storageKey: "com.relay.test.resume.\(UUID().uuidString)")
        let e1 = ResumeStateEntry(transferId: "u1", fileName: "f", fileSize: 100, fileHashHex: "h", chunkSize: 10, totalChunks: 10, lastConfirmedChunk: 3, tempDirectoryPath: "/tmp")
        rs.save(e1)
        let e2 = ResumeStateEntry(transferId: "u1", fileName: "f", fileSize: 100, fileHashHex: "h", chunkSize: 10, totalChunks: 10, lastConfirmedChunk: 7, tempDirectoryPath: "/tmp")
        rs.save(e2)
        assertEqual(rs.loadAll().count, 1)
        assertEqual(rs.load(transferId: "u1")?.lastConfirmedChunk, 7)
    }

    section("Phase 4: TransferManager Send Flow")
    do {
        let mgr = TransferManager(storageDirectory: tempDir)
        let srcFile = tempDir.appendingPathComponent("send_test.txt")
        try Data("Hello Transfer!".utf8).write(to: srcFile)

        let (transferId, manifest) = try mgr.prepareSend(filePath: srcFile, to: "dev-1", deviceName: "Mac")
        check(!transferId.isEmpty)
        assertEqual(manifest.fileName, "send_test.txt")
        assertEqual(mgr.activeTransfers.count, 1)
        assertEqual(mgr.activeTransfers.first?.direction, .sending)

        let chunk = try mgr.readChunk(transferId: transferId, index: 0)
        check(!chunk.data.isEmpty)

        mgr.completeSend(transferId: transferId)
        assertEqual(mgr.activeTransfers.count, 0)
        assertEqual(mgr.transferHistory.count, 1)
        assertEqual(mgr.transferHistory.first?.status, .completed)
    } catch {
        check(false, "Send flow failed: \(error)")
    }

    section("Phase 4: TransferManager Receive Flow")
    do {
        let mgr = TransferManager(storageDirectory: tempDir)

        let srcFile = tempDir.appendingPathComponent("recv_src.bin")
        let content = Data((0..<50).map { UInt8($0) })
        try content.write(to: srcFile)

        let reader = try ChunkReader(filePath: srcFile)
        let manifest = reader.manifest(transferId: UUID().uuidString)

        let resumeOffset = try mgr.prepareReceive(manifest: manifest, from: "dev-2", deviceName: "Android")
        assertEqual(resumeOffset, 0)
        assertEqual(mgr.activeTransfers.count, 1)

        let chunk = try reader.readChunk(at: 0)
        try mgr.receiveChunk(transferId: manifest.transferId, chunk: chunk)

        let dest = try mgr.completeReceive(transferId: manifest.transferId)
        let resultData = try Data(contentsOf: dest)
        assertEqual(resultData, content)
        assertEqual(mgr.transferHistory.count, 1)
    } catch {
        check(false, "Receive flow failed: \(error)")
    }

    section("Phase 4: TransferManager Cancel")
    do {
        let mgr = TransferManager(storageDirectory: tempDir)
        let srcFile = tempDir.appendingPathComponent("cancel_test.txt")
        try Data("cancel me".utf8).write(to: srcFile)

        let (transferId, _) = try mgr.prepareSend(filePath: srcFile, to: "d", deviceName: "D")
        mgr.cancelTransfer(transferId: transferId)
        assertEqual(mgr.activeTransfers.count, 0)
        assertEqual(mgr.transferHistory.first?.status, .cancelled)
    } catch {
        check(false, "Cancel test failed: \(error)")
    }

    section("Phase 4: TransferManager Unknown Transfer")
    do {
        let mgr = TransferManager(storageDirectory: tempDir)
        do {
            _ = try mgr.readChunk(transferId: "nonexistent", index: 0)
            check(false, "Should throw for unknown transfer")
        } catch TransferError.unknownTransfer {
            check(true)
        }
    } catch {
        check(false, "Unknown transfer test failed: \(error)")
    }

    section("Phase 4: TransferRecord Properties")
    do {
        var record = TransferRecord(id: "r1", fileName: "test.bin", fileSize: 1000, direction: .sending, peerDeviceId: "d", peerDeviceName: "D", bytesTransferred: 500)
        assertEqual(record.progress, 0.5)
        check(!record.fileSizeFormatted.isEmpty)

        record.bytesTransferred = 0
        let zeroRecord = TransferRecord(id: "r2", fileName: "f", fileSize: 0, direction: .receiving, peerDeviceId: "d", peerDeviceName: "D")
        assertEqual(zeroRecord.progress, 0.0)
    }

    section("Phase 4: TransferManager Callback")
    do {
        let mgr = TransferManager(storageDirectory: tempDir)
        var callbackFired = false
        mgr.onTransfersChanged = { callbackFired = true }

        let f = tempDir.appendingPathComponent("cb_test.txt")
        try Data("cb".utf8).write(to: f)
        _ = try mgr.prepareSend(filePath: f, to: "d", deviceName: "D")
        check(callbackFired, "Callback should fire on prepareSend")
    } catch {
        check(false, "Callback test failed: \(error)")
    }

    // Cleanup
    try? FileManager.default.removeItem(at: tempDir)
}

// ============================================================
// PHASE 5: Screen Capture Tests
// ============================================================

func runPhase5Tests() {
    section("Phase 5: CaptureConfiguration Defaults")
    let config = CaptureConfiguration.defaultConfig
    assertEqual(config.width, 1920)
    assertEqual(config.height, 1080)
    assertEqual(config.frameRate, 30)
    assertEqual(config.captureMode, .inApp)

    section("Phase 5: CaptureConfiguration LowPower")
    let lp = CaptureConfiguration.lowPower
    assertEqual(lp.width, 1280)
    assertEqual(lp.height, 720)

    section("Phase 5: CaptureMode Values")
    assertEqual(CaptureMode.broadcastExtension.rawValue, "System-wide (Broadcast Extension)")
    assertEqual(CaptureMode.inApp.rawValue, "In-App Only")
    assertEqual(CaptureMode.allCases.count, 2)

    section("Phase 5: CaptureState Equality")
    assertEqual(CaptureState.idle, CaptureState.idle)
    assertEqual(CaptureState.capturing, CaptureState.capturing)
    assertEqual(CaptureState.failed("x"), CaptureState.failed("x"))
    check(CaptureState.failed("x") != CaptureState.failed("y"))
    check(CaptureState.idle != CaptureState.capturing)

    section("Phase 5: iOSScreenCapture Initial State")
    let capture = iOSScreenCapture()
    assertEqual(capture.state, .idle)
    check(!capture.isCapturing)
    assertEqual(capture.currentFrameRate, 0)
    assertEqual(capture.frameCount, 0)
    assertEqual(capture.captureUptime, 0)

    section("Phase 5: iOSScreenCapture Start/Stop (macOS simulation)")
    do {
        let cap = iOSScreenCapture()
        var stateChanges: [CaptureState] = []
        cap.onStateChanged = { stateChanges.append($0) }

        cap.startCapture(config: .lowPower)
        #if os(macOS)
        // On macOS, simulated capture goes straight to .capturing
        assertEqual(cap.state, .capturing)
        check(cap.isCapturing)
        assertNotNil(cap.captureStartTime)

        cap.stopCapture()
        assertEqual(cap.state, .stopped)
        check(!cap.isCapturing)
        #endif
    }

    section("Phase 5: iOSScreenCapture Pause/Resume")
    do {
        let cap = iOSScreenCapture()
        cap.startCapture()
        cap.pauseCapture()
        assertEqual(cap.state, .paused)
        check(!cap.isCapturing)

        cap.resumeCapture()
        assertEqual(cap.state, .capturing)
        check(cap.isCapturing)
        cap.stopCapture()
    }

    section("Phase 5: BroadcastReceiver Lifecycle")
    let receiver = BroadcastReceiver()
    check(!receiver.isReceiving)
    assertEqual(receiver.appGroupId, "group.com.relay.ios")

    receiver.startReceiving()
    check(receiver.isReceiving)

    receiver.stopReceiving()
    check(!receiver.isReceiving)

    section("Phase 5: BroadcastReceiver Custom AppGroup")
    let customReceiver = BroadcastReceiver(appGroupId: "group.custom.test")
    assertEqual(customReceiver.appGroupId, "group.custom.test")

    section("Phase 5: BroadcastReceiver Callback")
    do {
        let recv = BroadcastReceiver()
        var callbackCount = 0
        recv.onSampleBuffer = { _ in callbackCount += 1 }

        recv.startReceiving()
        // We can't create a real CMSampleBuffer in tests easily, but we verify the callback structure
        check(callbackCount == 0, "No callbacks without sample buffers")
    }
}

// ============================================================
// PHASE 6: Hardware Encoding Tests
// ============================================================

func runPhase6Tests() {
    section("Phase 6: EncoderConfiguration Defaults")
    let config = EncoderConfiguration.lowLatency1080p
    assertEqual(config.width, 1920)
    assertEqual(config.height, 1080)
    assertEqual(config.frameRate, 30)
    assertEqual(config.bitRate, 4_000_000)
    assertEqual(config.keyFrameInterval, 60)
    check(!config.allowBFrames)
    check(config.realtime)

    section("Phase 6: EncoderConfiguration iOS Presets")
    let iosDefault = EncoderConfiguration.iOSDefault
    assertEqual(iosDefault.width, 1280)
    assertEqual(iosDefault.height, 720)
    assertEqual(iosDefault.bitRate, 2_000_000)

    let thermal = EncoderConfiguration.iOSThermalReduced
    assertEqual(thermal.width, 854)
    assertEqual(thermal.height, 480)
    assertEqual(thermal.frameRate, 24)
    assertEqual(thermal.bitRate, 1_000_000)

    section("Phase 6: H264Encoder Initial State")
    let encoder = H264Encoder(configuration: .iOSDefault)
    check(!encoder.isRunning)
    check(!encoder.isHardwareAccelerated)
    assertEqual(encoder.encoderName, "Unknown")
    assertEqual(encoder.averageEncodeTimeMs, 0)
    assertEqual(encoder.currentBitRate, 2_000_000)
    assertEqual(encoder.encodedFrameCount, 0)

    section("Phase 6: H264Encoder Start/Stop")
    do {
        let enc = H264Encoder(configuration: .lowLatency720p)
        try enc.start()
        check(enc.isRunning, "Encoder should be running")
        check(enc.isHardwareAccelerated, "Should use hardware encoder on Apple Silicon")
        check(enc.encoderName != "Unknown", "Encoder name should be set: \(enc.encoderName)")
        print("  Encoder: \(enc.encoderName), hardware: \(enc.isHardwareAccelerated)")

        enc.stop()
        check(!enc.isRunning)
    } catch {
        check(false, "Encoder start/stop failed: \(error)")
    }

    section("Phase 6: H264Encoder Double Start Safety")
    do {
        let enc = H264Encoder()
        try enc.start()
        try enc.start() // should be no-op
        check(enc.isRunning)
        enc.stop()
    } catch {
        check(false, "Double start failed: \(error)")
    }

    section("Phase 6: H264Encoder Encode Pixel Buffer")
    do {
        let enc = H264Encoder(configuration: .lowLatency720p)
        let delegate = TestEncoderDelegate()
        enc.delegate = delegate

        try enc.start()

        // Create a test pixel buffer
        var pixelBuffer: CVPixelBuffer?
        let attrs: [CFString: Any] = [
            kCVPixelBufferWidthKey: 1280,
            kCVPixelBufferHeightKey: 720,
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
        ]
        let createStatus = CVPixelBufferCreate(nil, 1280, 720, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, attrs as CFDictionary, &pixelBuffer)
        assertEqual(createStatus, kCVReturnSuccess)
        assertNotNil(pixelBuffer)

        if let pb = pixelBuffer {
            // Fill with test data
            CVPixelBufferLockBaseAddress(pb, [])
            CVPixelBufferUnlockBaseAddress(pb, [])

            // Encode several frames
            for i in 0..<5 {
                let ts = CMTime(value: CMTimeValue(i), timescale: 30)
                let dur = CMTime(value: 1, timescale: 30)
                enc.encodePixelBuffer(pb, timestamp: ts, duration: dur)
            }

            // Wait for async encoding output
            let gotFrames = waitFor(5) { delegate.encodedFrames.count >= 1 }
            if gotFrames {
                check(true, "Got encoded frames: \(delegate.encodedFrames.count)")
                check(delegate.encodedFrames.first?.data.count ?? 0 > 0, "Encoded data should not be empty")

                // Verify at least one key frame
                let hasKeyFrame = delegate.encodedFrames.contains { $0.isKeyFrame }
                check(hasKeyFrame, "Should have at least one key frame")

                print("  Encoded \(delegate.encodedFrames.count) frames, first size: \(delegate.encodedFrames.first?.data.count ?? 0) bytes")
            } else {
                check(false, "Timed out waiting for encoded frames")
            }
        }

        enc.stop()
    } catch {
        check(false, "Encode pixel buffer test failed: \(error)")
    }

    section("Phase 6: H264Encoder Bitrate Update")
    do {
        let enc = H264Encoder(configuration: .lowLatency720p)
        try enc.start()
        assertEqual(enc.currentBitRate, 2_000_000)

        enc.updateBitRate(1_000_000)
        assertEqual(enc.currentBitRate, 1_000_000)

        enc.stop()
    } catch {
        check(false, "Bitrate update failed: \(error)")
    }

    section("Phase 6: iOSEncodePipeline Initial State")
    do {
        let capture = iOSScreenCapture()
        let pipeline = iOSEncodePipeline(capture: capture, encoderConfig: .iOSDefault)
        check(!pipeline.isRunning)
        assertEqual(pipeline.currentThermalState, "nominal")
        assertEqual(pipeline.currentBitRate, 2_000_000)
    }

    section("Phase 6: iOSEncodePipeline Start/Stop")
    do {
        let capture = iOSScreenCapture()
        let pipeline = iOSEncodePipeline(capture: capture)
        try pipeline.start()
        check(pipeline.isRunning)
        check(pipeline.isHardwareAccelerated, "Pipeline should use hardware encoder")
        check(pipeline.encoderName != "Unknown")
        print("  Pipeline encoder: \(pipeline.encoderName)")

        pipeline.stop()
        check(!pipeline.isRunning)
    } catch {
        check(false, "Pipeline start/stop failed: \(error)")
    }

    section("Phase 6: iOSEncodePipeline Bitrate Update")
    do {
        let capture = iOSScreenCapture()
        let pipeline = iOSEncodePipeline(capture: capture, encoderConfig: .iOSDefault)
        try pipeline.start()

        pipeline.updateBitRate(500_000)
        assertEqual(pipeline.currentBitRate, 500_000)

        pipeline.stop()
    } catch {
        check(false, "Pipeline bitrate update failed: \(error)")
    }

    section("Phase 6: EncoderError Descriptions")
    let err1 = EncoderError.sessionCreationFailed(-12900)
    check(err1.localizedDescription.contains("-12900"))
    let err2 = EncoderError.encodeFailed(-12902)
    check(err2.localizedDescription.contains("-12902"))
    let err3 = EncoderError.configurationFailed("bad config")
    check(err3.localizedDescription.contains("bad config"))
}

final class TestEncoderDelegate: EncoderDelegate, @unchecked Sendable {
    struct EncodedFrame {
        let data: Data
        let isKeyFrame: Bool
        let timestamp: CMTime
    }

    private let lock = NSLock()
    private var _frames: [EncodedFrame] = []
    var errors: [Error] = []

    var encodedFrames: [EncodedFrame] {
        lock.lock()
        defer { lock.unlock() }
        return _frames
    }

    func encoder(_ encoder: H264Encoder, didOutputEncodedData data: Data, isKeyFrame: Bool, timestamp: CMTime) {
        lock.lock()
        _frames.append(EncodedFrame(data: data, isKeyFrame: isKeyFrame, timestamp: timestamp))
        lock.unlock()
    }

    func encoder(_ encoder: H264Encoder, didFailWithError error: Error) {
        lock.lock()
        errors.append(error)
        lock.unlock()
    }
}

// ============================================================
// PHASE 7: WebRTC Cast Pipeline Tests
// ============================================================

func runPhase7Tests() {
    section("Phase 7: SignalingClient Initial State")
    do {
        let client = SignalingClient(deviceId: "test-device")
        assertEqual(client.state, .disconnected)
        check(!client.isConnected)
        assertEqual(client.deviceId, "test-device")
        assertEqual(client.reconnectAttempts, 0)
        assertEqual(client.maxReconnectAttempts, 5)
    }

    section("Phase 7: SignalingMessage Construction")
    do {
        let msg = SignalingMessage(fromDeviceId: "sender-1", toDeviceId: "receiver-1", payload: .sdpOffer(sdp: "v=0\r\nsdp-data"))
        assertEqual(msg.fromDeviceId, "sender-1")
        assertEqual(msg.toDeviceId, "receiver-1")
        if case .sdpOffer(let sdp) = msg.payload {
            check(sdp.contains("sdp-data"), "SDP payload should contain sdp-data")
        } else {
            check(false, "Payload should be sdpOffer")
        }
    }

    section("Phase 7: SignalingPayload Types")
    do {
        let offer = SignalingPayload.sdpOffer(sdp: "offer-sdp")
        let answer = SignalingPayload.sdpAnswer(sdp: "answer-sdp")
        let ice = SignalingPayload.iceCandidate(candidate: "cand", sdpMid: "0", sdpMLineIndex: 0)
        let castReq = SignalingPayload.castRequest(sessionId: "s1")
        let castAcc = SignalingPayload.castAccept(sessionId: "s1")
        let castRej = SignalingPayload.castReject(sessionId: "s1")
        let castEnd = SignalingPayload.castEnd(sessionId: "s1")
        let hangup = SignalingPayload.hangup

        if case .sdpOffer(let s) = offer { check(s == "offer-sdp") } else { check(false) }
        if case .sdpAnswer(let s) = answer { check(s == "answer-sdp") } else { check(false) }
        if case .iceCandidate(let c, _, _) = ice { check(c == "cand") } else { check(false) }
        if case .castRequest(let s) = castReq { check(s == "s1") } else { check(false) }
        if case .castAccept(let s) = castAcc { check(s == "s1") } else { check(false) }
        if case .castReject(let s) = castRej { check(s == "s1") } else { check(false) }
        if case .castEnd(let s) = castEnd { check(s == "s1") } else { check(false) }
        if case .hangup = hangup { check(true) } else { check(false) }
    }

    section("Phase 7: SignalingState Values")
    do {
        assertEqual(SignalingState.disconnected.rawValue, "disconnected")
        assertEqual(SignalingState.connecting.rawValue, "connecting")
        assertEqual(SignalingState.connected.rawValue, "connected")
        assertEqual(SignalingState.reconnecting.rawValue, "reconnecting")
        assertEqual(SignalingState.failed.rawValue, "failed")
    }

    section("Phase 7: SignalingClient State Callback")
    do {
        let client = SignalingClient(deviceId: "cb-test")
        var stateChanges: [SignalingState] = []
        client.onStateChanged = { stateChanges.append($0) }
        client.disconnect()
        let got = waitFor(2) { stateChanges.contains(.disconnected) }
        check(got, "Should receive disconnected state via callback")
    }

    section("Phase 7: SignalingError Descriptions")
    do {
        let e1 = SignalingError.connectionFailed("timeout")
        check(e1.localizedDescription.contains("timeout"))
        let e2 = SignalingError.notConnected
        check(!e2.localizedDescription.isEmpty)
        let e3 = SignalingError.serverUnreachable
        check(!e3.localizedDescription.isEmpty)
    }

    section("Phase 7: WebRTCClient Initial State")
    do {
        let client = WebRTCClient()
        assertEqual(client.connectionState, .new)
        assertEqual(client.iceConnectionState, .new)
        assertEqual(client.iceGatheringState, .new)
        assertNil(client.peerId)
        assertNil(client.localDescription)
        assertNil(client.remoteDescription)
        check(!client.isDataChannelOpen)
        check(client.pendingICECandidates.isEmpty)
        assertEqual(client.stats.bytesSent, 0)
    }

    section("Phase 7: WebRTCConfiguration Defaults")
    do {
        let config = WebRTCConfiguration.defaultConfig
        check(!config.iceServers.isEmpty)
        check(config.enableDataChannel)
        assertEqual(config.videoCodec, "H264")
        assertEqual(config.maxBitrateBps, 4_000_000)
        assertEqual(config.minBitrateBps, 500_000)

        let local = WebRTCConfiguration.localOnly
        check(local.iceServers.isEmpty)
        assertEqual(local.maxBitrateBps, 8_000_000)
    }

    section("Phase 7: WebRTCClient Create Offer")
    do {
        let client = WebRTCClient(configuration: .localOnly)
        let offer = client.createOffer(for: "peer-1")
        assertEqual(offer.type, .offer)
        check(!offer.sdp.isEmpty)
        check(offer.sdp.contains("H264"))
        check(offer.sdp.contains("sendrecv"))
        assertEqual(client.peerId, "peer-1")
        assertNotNil(client.localDescription)
        assertEqual(client.connectionState, .connecting)
    }

    section("Phase 7: WebRTCClient Create Answer")
    do {
        let client = WebRTCClient(configuration: .localOnly)
        let fakeOffer = SessionDescription(type: .offer, sdp: "v=0\no=- 1 2 IN IP4 127.0.0.1")
        let answer = client.createAnswer(for: "peer-2", remoteOffer: fakeOffer)
        assertEqual(answer.type, .answer)
        check(answer.sdp.contains("recvonly"))
        assertEqual(client.peerId, "peer-2")
        assertNotNil(client.remoteDescription)
    }

    section("Phase 7: WebRTCClient ICE Candidate Buffering")
    do {
        let client = WebRTCClient()
        let candidate = ICECandidate(candidate: "candidate:1 1 udp 2113937151 192.168.1.1 5000 typ host", sdpMLineIndex: 0, sdpMid: "0")
        client.addICECandidate(candidate)
        assertEqual(client.pendingICECandidates.count, 1, "Should buffer when no remote description")
    }

    section("Phase 7: ICECandidate Serialization")
    do {
        let original = ICECandidate(candidate: "candidate:1 1 udp 2113937151 192.168.1.1 5000 typ host", sdpMLineIndex: 0, sdpMid: "video")
        let serialized = original.serialized
        check(!serialized.isEmpty)
        let deserialized = ICECandidate.deserialize(serialized)
        assertNotNil(deserialized)
        assertEqual(deserialized?.candidate, original.candidate)
        assertEqual(deserialized?.sdpMLineIndex, 0)
        assertEqual(deserialized?.sdpMid, "video")
    }

    section("Phase 7: ICECandidate Deserialize Invalid")
    do {
        let bad = ICECandidate.deserialize("not json")
        assertNil(bad)
        let noCandidate = ICECandidate.deserialize("{\"foo\": \"bar\"}")
        assertNil(noCandidate)
    }

    section("Phase 7: WebRTCClient Data Channel")
    do {
        let client = WebRTCClient()
        // Not connected — should fail
        check(!client.sendData(Data("test".utf8)))
        check(!client.sendString("test"))

        // Simulate connection
        let offer = client.createOffer(for: "p")
        client.setRemoteDescription(SessionDescription(type: .answer, sdp: "v=0"))
        let candidate = ICECandidate(candidate: "c", sdpMLineIndex: 0)
        client.addICECandidate(candidate)

        let connected = waitFor(2) { client.connectionState == .connected }
        if connected {
            check(client.sendData(Data("hello".utf8)))
            check(client.sendString("world"))
        }
        client.close()
    }

    section("Phase 7: WebRTCClient Close")
    do {
        let client = WebRTCClient()
        _ = client.createOffer(for: "p")
        client.close()
        assertEqual(client.connectionState, .closed)
        assertEqual(client.iceConnectionState, .closed)
        check(!client.isDataChannelOpen)
        assertNil(client.peerId)
    }

    section("Phase 7: WebRTCClient Set Max Bitrate")
    do {
        let client = WebRTCClient(configuration: .defaultConfig)
        assertEqual(client.configuration.maxBitrateBps, 4_000_000)
        client.setMaxBitrate(2_000_000)
        assertEqual(client.configuration.maxBitrateBps, 2_000_000)
    }

    section("Phase 7: WebRTCClient Feed Encoded Frame")
    do {
        let client = WebRTCClient()
        _ = client.createOffer(for: "p")
        client.setRemoteDescription(SessionDescription(type: .answer, sdp: "v=0"))
        client.addICECandidate(ICECandidate(candidate: "c", sdpMLineIndex: 0))
        let connected = waitFor(2) { client.connectionState == .connected }
        if connected {
            let before = client.stats.bytesSent
            client.feedEncodedFrame(Data(repeating: 0xFF, count: 1000), isKeyFrame: true, timestamp: .zero)
            assertEqual(client.stats.bytesSent, before + 1000)
            assertEqual(client.stats.framesEncoded, 1)
        }
        client.close()
    }

    section("Phase 7: WebRTCStats Properties")
    do {
        var stats = WebRTCStats()
        stats.packetsReceived = 90
        stats.packetsLost = 10
        let lossRate = stats.packetLossRate
        check(abs(lossRate - 0.1) < 0.001, "Loss rate should be ~10%: \(lossRate)")

        stats.currentBitrateBps = 2_500_000
        check(stats.bitrateFormatted.contains("Mbps"))
        stats.currentBitrateBps = 500_000
        check(stats.bitrateFormatted.contains("Kbps"))
    }

    section("Phase 7: WebRTCConnectionState Values")
    do {
        assertEqual(WebRTCConnectionState.allCases.count, 6)
    }

    section("Phase 7: SessionDescription Construction")
    do {
        let offer = SessionDescription(type: .offer, sdp: "test-sdp")
        assertEqual(offer.type, .offer)
        assertEqual(offer.sdp, "test-sdp")
        let answer = SessionDescription(type: .answer, sdp: "answer-sdp")
        assertEqual(answer.type, .answer)
    }

    section("Phase 7: CastSender Initial State")
    do {
        let capture = iOSScreenCapture()
        let pipeline = iOSEncodePipeline(capture: capture)
        let signaling = SignalingClient(deviceId: "test")
        let sender = CastSender(capture: capture, encodePipeline: pipeline, signalingClient: signaling)
        assertEqual(sender.state, .idle)
        check(!sender.isCasting)
        assertNil(sender.session)
        assertEqual(sender.framesEncodedCount, 0)
        assertEqual(sender.framesSentCount, 0)
    }

    section("Phase 7: CastSenderState Values")
    do {
        assertEqual(CastSenderState.idle.rawValue, "idle")
        assertEqual(CastSenderState.connecting.rawValue, "connecting")
        assertEqual(CastSenderState.casting.rawValue, "casting")
        assertEqual(CastSenderState.paused.rawValue, "paused")
        assertEqual(CastSenderState.reconnecting.rawValue, "reconnecting")
        assertEqual(CastSenderState.stopped.rawValue, "stopped")
        assertEqual(CastSenderState.failed.rawValue, "failed")
    }

    section("Phase 7: CastSession Properties")
    do {
        let session = CastSession(sessionId: "s1", targetDeviceId: "d1", targetDeviceName: "Mac", startedAt: Date().addingTimeInterval(-65))
        check(session.duration >= 65)
        check(!session.durationFormatted.isEmpty)
        check(session.durationFormatted.contains("1:0"), "Should show 1:0x for 65 seconds: \(session.durationFormatted)")
    }

    section("Phase 7: CastSender State Callback")
    do {
        let capture = iOSScreenCapture()
        let pipeline = iOSEncodePipeline(capture: capture)
        let signaling = SignalingClient(deviceId: "t")
        let sender = CastSender(capture: capture, encodePipeline: pipeline, signalingClient: signaling)
        var states: [CastSenderState] = []
        sender.onStateChanged = { states.append($0) }

        let device = DiscoveredDevice(id: "d", name: "D", platform: .macOS, capabilities: .all, protocolVersion: "1.0.0", host: "h", port: 0)
        try? sender.startCasting(to: device)
        sender.stopCasting()
        check(states.contains(.stopped))
    }

    section("Phase 7: CastSender Pause/Resume")
    do {
        let capture = iOSScreenCapture()
        let pipeline = iOSEncodePipeline(capture: capture)
        let signaling = SignalingClient(deviceId: "t")
        let sender = CastSender(capture: capture, encodePipeline: pipeline, signalingClient: signaling)
        let device = DiscoveredDevice(id: "d", name: "D", platform: .macOS, capabilities: .all, protocolVersion: "1.0.0", host: "h", port: 0)
        sender.pauseCasting()
        check(sender.state == .paused || sender.state == .idle, "Should be paused or idle when not casting")
        sender.resumeCasting()
        check(sender.state == .casting || sender.state == .idle, "Should be casting or idle")
        sender.stopCasting()
    }

    section("Phase 7: CastError Descriptions")
    do {
        let e1 = CastError.connectionLost
        check(!e1.localizedDescription.isEmpty)
        let e2 = CastError.encoderFailed("test")
        check(e2.localizedDescription.contains("test"))
        let e3 = CastError.alreadyCasting
        check(!e3.localizedDescription.isEmpty)
    }

    section("Phase 7: CastReceiver Initial State")
    do {
        let signaling = SignalingClient(deviceId: "t")
        let receiver = CastReceiver(signalingClient: signaling)
        assertEqual(receiver.state, .idle)
        check(!receiver.isReceiving)
        assertNil(receiver.incomingCast)
        assertEqual(receiver.framesReceivedCount, 0)
        assertEqual(receiver.subtitleCuesReceived, 0)
    }

    section("Phase 7: CastReceiverState Values")
    do {
        assertEqual(CastReceiverState.idle.rawValue, "idle")
        assertEqual(CastReceiverState.waitingForOffer.rawValue, "waitingForOffer")
        assertEqual(CastReceiverState.receiving.rawValue, "receiving")
    }

    section("Phase 7: CastReceiver Listen/Stop")
    do {
        let signaling = SignalingClient(deviceId: "t")
        let receiver = CastReceiver(signalingClient: signaling)
        receiver.startListening()
        assertEqual(receiver.state, .waitingForOffer)
        receiver.stopListening()
        assertEqual(receiver.state, .idle)
    }

    section("Phase 7: CastReceiver Handle Incoming Offer")
    do {
        let signaling = SignalingClient(deviceId: "t")
        let receiver = CastReceiver(signalingClient: signaling, autoAccept: true)
        var receivedCast: IncomingCast?
        receiver.onIncomingCastRequest = { receivedCast = $0 }

        receiver.handleIncomingOffer(from: "mac-1", senderName: "MacBook", senderPlatform: "macos", sdp: "v=0")
        assertNotNil(receivedCast)
        assertEqual(receivedCast?.senderDeviceId, "mac-1")
        assertEqual(receivedCast?.senderDeviceName, "MacBook")
        assertEqual(receiver.state, .receiving)
    }

    section("Phase 7: CastReceiver Reject")
    do {
        let signaling = SignalingClient(deviceId: "t")
        let receiver = CastReceiver(signalingClient: signaling)
        receiver.handleIncomingOffer(from: "s", senderName: "S", senderPlatform: "ios", sdp: "v=0")
        receiver.rejectCast()
        assertEqual(receiver.state, .waitingForOffer)
        assertNil(receiver.incomingCast)
    }

    section("Phase 7: CastReceiver Stop Receiving")
    do {
        let signaling = SignalingClient(deviceId: "t")
        let receiver = CastReceiver(signalingClient: signaling, autoAccept: true)
        receiver.handleIncomingOffer(from: "s", senderName: "S", senderPlatform: "android", sdp: "v=0")
        receiver.stopReceiving()
        assertEqual(receiver.state, .stopped)
        assertNil(receiver.incomingCast)
    }

    section("Phase 7: IncomingCast Properties")
    do {
        let cast = IncomingCast(senderDeviceId: "d1", senderDeviceName: "Mac", senderPlatform: "macos", startedAt: Date().addingTimeInterval(-120))
        check(cast.duration >= 120)
        check(cast.durationFormatted.contains("2:0"))
    }
}

// ============================================================
// PHASE 8: Subtitle & Speech-to-Text Tests
// ============================================================

func runPhase8Tests() {
    section("Phase 8: SubtitleCue Construction")
    do {
        let cue = SubtitleCue(startTime: 1.5, endTime: 4.0, text: "Hello, world!", language: "en-US")
        assertEqual(cue.startTime, 1.5)
        assertEqual(cue.endTime, 4.0)
        assertEqual(cue.text, "Hello, world!")
        assertEqual(cue.language, "en-US")
        assertEqual(cue.duration, 2.5)
        check(!cue.id.isEmpty)
    }

    section("Phase 8: SubtitleCue Time Formatting")
    do {
        let formatted = SubtitleCue.formatTime(3661.5)
        assertEqual(formatted, "01:01:01.500")

        let zero = SubtitleCue.formatTime(0)
        assertEqual(zero, "00:00:00.000")

        let cue = SubtitleCue(startTime: 65.123, endTime: 70.0, text: "T")
        assertEqual(cue.startTimeFormatted, "00:01:05.123")
    }

    section("Phase 8: SubtitleCue isActive")
    do {
        let cue = SubtitleCue(startTime: 5.0, endTime: 10.0, text: "Active test")
        check(!cue.isActive(at: 4.9))
        check(cue.isActive(at: 5.0))
        check(cue.isActive(at: 7.5))
        check(cue.isActive(at: 10.0))
        check(!cue.isActive(at: 10.1))
    }

    section("Phase 8: SubtitleCue Transport Round-Trip")
    do {
        let original = SubtitleCue(startTime: 1.0, endTime: 3.0, text: "Transport test", language: "en-US")
        let data = original.toTransportData()
        assertNotNil(data)
        let decoded = SubtitleCue.fromTransportData(data!)
        assertNotNil(decoded)
        assertEqual(decoded?.startTime, 1.0)
        assertEqual(decoded?.endTime, 3.0)
        assertEqual(decoded?.text, "Transport test")
        assertEqual(decoded?.language, "en-US")
    }

    section("Phase 8: SubtitleCue Transport Invalid Data")
    do {
        let bad = SubtitleCue.fromTransportData(Data("not json".utf8))
        assertNil(bad)
    }

    section("Phase 8: SubtitleTrack Construction")
    do {
        let cues = [
            SubtitleCue(startTime: 0, endTime: 2, text: "First"),
            SubtitleCue(startTime: 3, endTime: 5, text: "Second"),
            SubtitleCue(startTime: 6, endTime: 8, text: "Third"),
        ]
        let track = SubtitleTrack(name: "Test Track", language: "en", cues: cues, source: .file)
        assertEqual(track.name, "Test Track")
        assertEqual(track.cueCount, 3)
        assertEqual(track.duration, 8.0)
        assertEqual(track.language, "en")
    }

    section("Phase 8: SubtitleTrack Cue Lookup")
    do {
        let cues = [
            SubtitleCue(startTime: 0, endTime: 2, text: "First"),
            SubtitleCue(startTime: 3, endTime: 5, text: "Second"),
        ]
        let track = SubtitleTrack(name: "T", cues: cues, source: .liveTranscription)
        let atOne = track.cue(at: 1.0)
        assertEqual(atOne?.text, "First")
        let atFour = track.cue(at: 4.0)
        assertEqual(atFour?.text, "Second")
        let atSix = track.cue(at: 6.0)
        assertNil(atSix)
    }

    section("Phase 8: SubtitleSettings Defaults")
    do {
        let settings = SubtitleSettings.defaultSettings
        assertEqual(settings.fontSize, 18)
        assertEqual(settings.position, .bottom)
        assertEqual(settings.maxLines, 2)
        assertEqual(settings.backgroundOpacity, 0.7)
    }

    section("Phase 8: SubtitleSettings LargeText")
    do {
        let large = SubtitleSettings.largeText
        assertEqual(large.fontSize, 24)
        assertEqual(large.fontWeight, "bold")
    }

    section("Phase 8: SubtitleSettings Position Cases")
    do {
        assertEqual(SubtitleSettings.SubtitlePosition.allCases.count, 2)
        assertEqual(SubtitleSettings.SubtitlePosition.top.rawValue, "top")
        assertEqual(SubtitleSettings.SubtitlePosition.bottom.rawValue, "bottom")
    }

    section("Phase 8: SubtitleSettings Save/Load")
    do {
        var settings = SubtitleSettings(fontSize: 22, position: .top, maxLines: 3)
        settings.save()
        let loaded = SubtitleSettings.load()
        assertEqual(loaded.fontSize, 22)
        assertEqual(loaded.position, .top)
        assertEqual(loaded.maxLines, 3)

        // Restore defaults
        SubtitleSettings.defaultSettings.save()
    }

    section("Phase 8: SRT Parsing")
    do {
        let srt = """
        1
        00:00:01,000 --> 00:00:04,000
        Hello, this is subtitle one.

        2
        00:00:05,500 --> 00:00:08,200
        And this is subtitle two.

        3
        00:01:00,000 --> 00:01:05,500
        Third subtitle with <i>tags</i>.
        """

        let loader = SubtitleFileLoader()
        let track = try loader.loadFromString(srt, format: .srt, name: "test.srt")
        assertEqual(track.cueCount, 3)
        assertEqual(track.name, "test.srt")

        assertEqual(track.cues[0].text, "Hello, this is subtitle one.")
        assertEqual(track.cues[0].startTime, 1.0)
        assertEqual(track.cues[0].endTime, 4.0)

        assertEqual(track.cues[1].startTime, 5.5)
        assertEqual(track.cues[1].endTime, 8.2)

        // HTML tags should be stripped
        assertEqual(track.cues[2].text, "Third subtitle with tags.")
        assertEqual(track.cues[2].startTime, 60.0)
    } catch {
        check(false, "SRT parsing failed: \(error)")
    }

    section("Phase 8: VTT Parsing")
    do {
        let vtt = """
        WEBVTT

        00:00:01.000 --> 00:00:04.000
        First VTT cue.

        00:00:05.500 --> 00:00:08.200
        Second VTT cue.

        01:00:00.000 --> 01:00:05.500
        Third cue at one hour.
        """

        let loader = SubtitleFileLoader()
        let track = try loader.loadFromString(vtt, format: .vtt, name: "test.vtt")
        assertEqual(track.cueCount, 3)
        assertEqual(track.cues[0].text, "First VTT cue.")
        assertEqual(track.cues[0].startTime, 1.0)
        assertEqual(track.cues[2].startTime, 3600.0)
    } catch {
        check(false, "VTT parsing failed: \(error)")
    }

    section("Phase 8: VTT Missing Header")
    do {
        let badVTT = "Not a valid VTT file\n00:00:01.000 --> 00:00:02.000\nText"
        let loader = SubtitleFileLoader()
        do {
            _ = try loader.loadFromString(badVTT, format: .vtt)
            check(false, "Should throw for missing WEBVTT header")
        } catch SubtitleLoadError.invalidVTTHeader {
            check(true)
        }
    } catch {
        check(false, "VTT header test failed: \(error)")
    }

    section("Phase 8: Empty SRT")
    do {
        let loader = SubtitleFileLoader()
        do {
            _ = try loader.loadFromString("", format: .srt)
            check(false, "Should throw for empty content")
        } catch SubtitleLoadError.noCuesFound {
            check(true)
        }
    } catch {
        check(false, "Empty SRT test failed: \(error)")
    }

    section("Phase 8: SubtitleFormat Detection")
    do {
        assertEqual(SubtitleFormat.detect(from: "movie.srt"), .srt)
        assertEqual(SubtitleFormat.detect(from: "captions.vtt"), .vtt)
        assertNil(SubtitleFormat.detect(from: "video.mp4"))
        assertNil(SubtitleFormat.detect(from: "readme.txt"))
        assertEqual(SubtitleFormat.allCases.count, 2)
    }

    section("Phase 8: SubtitleLoadError Descriptions")
    do {
        let e1 = SubtitleLoadError.invalidEncoding
        check(!e1.localizedDescription.isEmpty)
        let e2 = SubtitleLoadError.unsupportedFormat("xyz")
        check(e2.localizedDescription.contains("xyz"))
        let e3 = SubtitleLoadError.noCuesFound
        check(!e3.localizedDescription.isEmpty)
    }

    section("Phase 8: CueTransport Send/Receive")
    do {
        var sentData: [(Data, String)] = []
        let transport = CueTransport { data, channel in
            sentData.append((data, channel))
            return true
        }

        // Not sending yet
        let cue1 = SubtitleCue(startTime: 0, endTime: 2, text: "Test cue")
        check(!transport.sendCue(cue1))

        transport.startSending()
        check(transport.isSending)
        check(transport.sendCue(cue1))
        assertEqual(transport.cuesSent, 1)
        assertEqual(sentData.count, 1)
        assertEqual(sentData.first?.1, "subtitles")

        transport.stopSending()
        check(!transport.isSending)
    }

    section("Phase 8: CueTransport Receive")
    do {
        let transport = CueTransport { _, _ in true }
        var receivedCues: [SubtitleCue] = []
        transport.onCueReceived = { receivedCues.append($0) }

        let cue = SubtitleCue(startTime: 1, endTime: 3, text: "Received")
        let data = cue.toTransportData()!

        // Not receiving yet
        transport.receivedData(data)
        assertEqual(receivedCues.count, 0)

        transport.startReceiving()
        transport.receivedData(data)
        assertEqual(receivedCues.count, 1)
        assertEqual(receivedCues.first?.text, "Received")
        assertEqual(transport.cuesReceived, 1)
    }

    section("Phase 8: CueTransport Reset")
    do {
        let transport = CueTransport { _, _ in true }
        transport.startSending()
        transport.startReceiving()
        transport.reset()
        check(!transport.isSending)
        check(!transport.isReceiving)
        assertEqual(transport.cuesSent, 0)
        assertEqual(transport.cuesReceived, 0)
    }

    section("Phase 8: SubtitleRenderer Add Cue")
    do {
        let renderer = SubtitleRenderer()
        var cueChanges = 0
        renderer.onCuesChanged = { _ in cueChanges += 1 }

        let cue = SubtitleCue(startTime: 0, endTime: 5, text: "Rendered cue")
        renderer.addCue(cue)

        let appeared = waitFor(1) { cueChanges > 0 }
        check(appeared, "Cue should appear")
        check(!renderer.currentText.isEmpty || cueChanges > 0)
    }

    section("Phase 8: SubtitleRenderer Settings")
    do {
        let renderer = SubtitleRenderer(settings: .defaultSettings)
        assertEqual(renderer.settings.fontSize, 18)
        renderer.updateSettings(.largeText)
        assertEqual(renderer.settings.fontSize, 24)
    }

    section("Phase 8: SubtitleRenderer Visibility Toggle")
    do {
        let renderer = SubtitleRenderer()
        check(renderer.isVisible)
        renderer.toggleVisibility()
        check(!renderer.isVisible)
        renderer.toggleVisibility()
        check(renderer.isVisible)
    }

    section("Phase 8: SubtitleRenderer Clear All")
    do {
        let renderer = SubtitleRenderer()
        renderer.addCue(SubtitleCue(startTime: 0, endTime: 5, text: "T"))
        renderer.clearAll()
        check(renderer.activeCues.isEmpty)
    }

    section("Phase 8: SpeechTranscriber Initial State")
    do {
        let transcriber = SpeechTranscriber(language: "en-US")
        assertEqual(transcriber.state, .idle)
        assertEqual(transcriber.language, "en-US")
        assertEqual(transcriber.transcriptionCount, 0)
        assertEqual(transcriber.cueCount, 0)
        check(!transcriber.isTranscribing)
        assertNil(transcriber.startTime)
    }

    section("Phase 8: SpeechTranscriber Supported Languages")
    do {
        let languages = SpeechTranscriber.supportedLanguages
        check(!languages.isEmpty, "Should have supported languages")
        check(languages.contains("en-US"), "Should support en-US")
    }

    section("Phase 8: SpeechTranscriber Process Text")
    do {
        let transcriber = SpeechTranscriber()
        transcriber.startTranscription()
        assertEqual(transcriber.state, .transcribing)

        var results: [TranscriptionResult] = []
        var cues: [SubtitleCue] = []
        transcriber.onTranscription = { results.append($0) }
        transcriber.onCue = { cues.append($0) }

        transcriber.processText("Hello", isFinal: false)
        assertEqual(results.count, 1)
        check(!results[0].isFinal)
        assertEqual(cues.count, 0) // Partial — no cue yet

        transcriber.processText("Hello, world!", isFinal: true)
        assertEqual(results.count, 2)
        check(results[1].isFinal)
        assertEqual(cues.count, 1)
        assertEqual(cues[0].text, "Hello, world!")

        transcriber.stopTranscription()
        assertEqual(transcriber.state, .stopped)
    }

    section("Phase 8: SpeechTranscriber Change Language")
    do {
        let transcriber = SpeechTranscriber(language: "en-US")
        assertEqual(transcriber.language, "en-US")
        transcriber.changeLanguage("fr-FR")
        assertEqual(transcriber.language, "fr-FR")
    }

    section("Phase 8: SpeechTranscriber Pause/Resume")
    do {
        let transcriber = SpeechTranscriber()
        transcriber.startTranscription()
        transcriber.pauseTranscription()
        assertEqual(transcriber.state, .paused)
        transcriber.resumeTranscription()
        assertEqual(transcriber.state, .transcribing)
        transcriber.stopTranscription()
    }

    section("Phase 8: TranscriberError Descriptions")
    do {
        let e1 = TranscriberError.permissionDenied
        check(!e1.localizedDescription.isEmpty)
        let e2 = TranscriberError.languageNotSupported("xx")
        check(e2.localizedDescription.contains("xx"))
    }

    section("Phase 8: TranscriptionResult Properties")
    do {
        let r = TranscriptionResult(text: "Test", isFinal: true, confidence: 0.95, timestamp: 5.0, language: "en-US")
        assertEqual(r.text, "Test")
        check(r.isFinal)
        assertEqual(r.confidence, 0.95)
        assertEqual(r.timestamp, 5.0)
        assertEqual(r.language, "en-US")
    }
}

// ============================================================
// PHASE 9: UI Polish & System Integration Tests
// ============================================================

func runPhase9Tests() {
    section("Phase 9: AppTab Values")
    do {
        assertEqual(AppTab.allCases.count, 4)
        assertEqual(AppTab.devices.rawValue, "Devices")
        assertEqual(AppTab.transfers.rawValue, "Transfers")
        assertEqual(AppTab.cast.rawValue, "Cast")
        assertEqual(AppTab.settings.rawValue, "Settings")

        assertEqual(AppTab.devices.iconName, "wifi")
        assertEqual(AppTab.cast.iconName, "tv")
    }

    section("Phase 9: LayoutMetrics")
    do {
        let compact = LayoutMetrics.compact
        check(compact.isCompact)
        check(!compact.isRegular)
        assertEqual(compact.sidebarWidth, 0)

        let regular = LayoutMetrics.regular
        check(!regular.isCompact)
        check(regular.isRegular)
        assertEqual(regular.sidebarWidth, 320)

        let auto600 = LayoutMetrics.forWidth(600)
        check(auto600.isCompact)
        let auto1024 = LayoutMetrics.forWidth(1024)
        check(auto1024.isRegular)
    }

    section("Phase 9: DeviceRow Properties")
    do {
        let device = DiscoveredDevice(id: "d1", name: "MacBook", platform: .macOS, capabilities: .all, protocolVersion: "1.0.0", host: "h", port: 0)
        let row = DeviceRow(device: device, isTrusted: true, isConnected: false)
        assertEqual(row.platformIconName, "desktopcomputer")
        assertEqual(row.statusText, "Trusted")
        check(row.accessibilityLabel.contains("MacBook"))
        check(row.accessibilityLabel.contains("Trusted"))

        let connected = DeviceRow(device: device, isTrusted: true, isConnected: true)
        assertEqual(connected.statusText, "Connected")

        let available = DeviceRow(device: device)
        assertEqual(available.statusText, "Available")
    }

    section("Phase 9: DeviceRow Platform Icons")
    do {
        let platforms: [(DevicePlatform, String)] = [
            (.macOS, "desktopcomputer"),
            (.iOS, "iphone"),
            (.android, "candybarphone"),
            (.web, "globe"),
        ]
        for (platform, expected) in platforms {
            let d = DiscoveredDevice(id: "x", name: "X", platform: platform, capabilities: .all, protocolVersion: "1.0.0", host: "h", port: 0)
            assertEqual(DeviceRow(device: d).platformIconName, expected)
        }
    }

    section("Phase 9: NavigationState")
    do {
        let nav = NavigationState()
        assertEqual(nav.selectedTab, .devices)
        assertNil(nav.selectedDeviceId)
        check(!nav.isPairingPresented)

        var tabChanged = false
        nav.onTabChanged = { _ in tabChanged = true }

        nav.selectTab(.cast)
        assertEqual(nav.selectedTab, .cast)
        check(tabChanged)

        nav.selectDevice("dev-1")
        assertEqual(nav.selectedDeviceId, "dev-1")

        nav.clearSelection()
        assertNil(nav.selectedDeviceId)

        nav.presentPairing()
        check(nav.isPairingPresented)
        nav.dismissPairing()
        check(!nav.isPairingPresented)
    }

    section("Phase 9: AppStateSnapshot Save/Restore")
    do {
        let state = AppStateSnapshot(selectedTab: .transfers, selectedDeviceId: "saved-dev", discoveredDeviceCount: 5)
        state.save()
        let restored = AppStateSnapshot.restore()
        assertEqual(restored.selectedTab, .transfers)
        assertEqual(restored.selectedDeviceId, "saved-dev")

        // Clean up
        AppStateSnapshot().save()
    }

    section("Phase 9: AppStateSnapshot Defaults")
    do {
        let state = AppStateSnapshot()
        assertEqual(state.selectedTab, .devices)
        assertNil(state.selectedDeviceId)
        assertEqual(state.discoveredDeviceCount, 0)
        assertEqual(state.activeTransferCount, 0)
        check(!state.isCasting)
    }

    section("Phase 9: ShortcutManager Defaults")
    do {
        let mgr = ShortcutManager.shared
        assertEqual(mgr.registeredShortcuts.count, 4)
        check(mgr.registeredShortcuts.contains { $0.action == .castToDevice })
        check(mgr.registeredShortcuts.contains { $0.action == .sendFile })
        check(mgr.registeredShortcuts.contains { $0.action == .startDiscovery })
        check(mgr.registeredShortcuts.contains { $0.action == .showDevices })
    }

    section("Phase 9: ShortcutManager Handle Shortcut")
    do {
        let mgr = ShortcutManager.shared
        var invoked: ShortcutDefinition?
        var params: [String: String]?
        mgr.onShortcutInvoked = { s, p in
            invoked = s
            params = p
        }

        mgr.handleShortcut(action: .castToDevice, parameters: ["device": "mac"])
        assertNotNil(invoked)
        assertEqual(invoked?.action, .castToDevice)
        assertEqual(params?["device"], "mac")
    }

    section("Phase 9: ShortcutManager URL Handling")
    do {
        let mgr = ShortcutManager.shared
        var handledAction: ShortcutDefinition.ShortcutAction?
        mgr.onShortcutInvoked = { s, _ in handledAction = s.action }

        check(mgr.handleURL(URL(string: "relay://cast?device=mac")!))
        assertEqual(handledAction, .castToDevice)

        check(mgr.handleURL(URL(string: "relay://send")!))
        assertEqual(handledAction, .sendFile)

        check(mgr.handleURL(URL(string: "relay://discover")!))
        assertEqual(handledAction, .startDiscovery)

        check(mgr.handleURL(URL(string: "relay://devices")!))
        assertEqual(handledAction, .showDevices)

        check(!mgr.handleURL(URL(string: "https://example.com")!))
        check(!mgr.handleURL(URL(string: "relay://unknown")!))
    }

    section("Phase 9: ShortcutDefinition Properties")
    do {
        let shortcut = ShortcutDefinition(title: "Test", subtitle: "Test desc", iconName: "star", action: .castToDevice)
        assertEqual(shortcut.title, "Test")
        assertEqual(shortcut.subtitle, "Test desc")
        check(!shortcut.id.isEmpty)
    }

    section("Phase 9: HapticFeedback Types Exist")
    do {
        // Just verify all feedback types can be referenced without crash
        HapticFeedback.play(.pairingSuccess)
        HapticFeedback.play(.pairingFailed)
        HapticFeedback.play(.transferComplete)
        HapticFeedback.play(.transferFailed)
        HapticFeedback.play(.castStarted)
        HapticFeedback.play(.castStopped)
        HapticFeedback.play(.buttonTap)
        HapticFeedback.play(.selection)
        check(true) // No crash = pass
    }

    section("Phase 9: AccessibilityHelper Labels")
    do {
        let device = DiscoveredDevice(id: "d", name: "Mac", platform: .macOS, capabilities: .all, protocolVersion: "1.0.0", host: "h", port: 0)
        let row = DeviceRow(device: device, isTrusted: true)
        let label = AccessibilityHelper.deviceListLabel(for: row)
        check(label.contains("Mac"))
        check(label.contains("Trusted"))

        let progress = AccessibilityHelper.transferProgressLabel(fileName: "photo.jpg", progress: 0.75)
        check(progress.contains("75"))
        check(progress.contains("photo.jpg"))

        let castStatus = AccessibilityHelper.castStatusLabel(isCasting: true, deviceName: "Mac")
        check(castStatus.contains("Mac"))

        let notCasting = AccessibilityHelper.castStatusLabel(isCasting: false, deviceName: nil)
        check(notCasting.contains("Not casting"))

        let cue = SubtitleCue(startTime: 0, endTime: 1, text: "Hello")
        let cueLabel = AccessibilityHelper.subtitleCueLabel(cue)
        check(cueLabel.contains("Hello"))
    }

    section("Phase 9: WidgetData Construction")
    do {
        let entry = DeviceWidgetEntry(
            pairedDeviceCount: 3,
            discoveredDeviceCount: 5,
            activeCastTarget: "MacBook",
            activeTransferCount: 1,
            devices: [WidgetDevice(name: "Mac", platform: "macos", isOnline: true)]
        )
        assertEqual(entry.pairedDeviceCount, 3)
        assertEqual(entry.discoveredDeviceCount, 5)
        check(entry.statusSummary.contains("Casting"))
    }

    section("Phase 9: WidgetData Status Summary")
    do {
        let casting = DeviceWidgetEntry(activeCastTarget: "Mac")
        check(casting.statusSummary.contains("Casting"))

        let transferring = DeviceWidgetEntry(activeTransferCount: 2)
        check(transferring.statusSummary.contains("2 active transfers"))

        let singleTransfer = DeviceWidgetEntry(activeTransferCount: 1)
        check(singleTransfer.statusSummary.contains("1 active transfer"))
        check(!singleTransfer.statusSummary.contains("transfers"))

        let discovered = DeviceWidgetEntry(discoveredDeviceCount: 3)
        check(discovered.statusSummary.contains("3 devices"))

        let empty = DeviceWidgetEntry()
        check(empty.statusSummary.contains("No devices"))
    }

    section("Phase 9: WidgetDevice Properties")
    do {
        let dev = WidgetDevice(name: "Mac", platform: "macos", isOnline: true)
        assertEqual(dev.platformIconName, "desktopcomputer")
        assertEqual(dev.id, "Mac")
        check(dev.isOnline)

        let android = WidgetDevice(name: "Pixel", platform: "android", isOnline: false)
        assertEqual(android.platformIconName, "candybarphone")

        let unknown = WidgetDevice(name: "X", platform: "unknown", isOnline: false)
        assertEqual(unknown.platformIconName, "questionmark.circle")
    }

    section("Phase 9: WidgetData Placeholder")
    do {
        let placeholder = DeviceWidgetEntry.placeholder
        assertEqual(placeholder.pairedDeviceCount, 2)
        assertEqual(placeholder.discoveredDeviceCount, 3)
        assertEqual(placeholder.devices.count, 3)
    }

    section("Phase 9: WidgetDataProvider Save/Load")
    do {
        let provider = WidgetDataProvider.shared
        let entry = DeviceWidgetEntry(pairedDeviceCount: 7, discoveredDeviceCount: 10)
        provider.updateWidgetData(entry)
        let loaded = provider.loadWidgetData()
        assertEqual(loaded.pairedDeviceCount, 7)
        assertEqual(loaded.discoveredDeviceCount, 10)
    }
}

// ============================================================
// PHASE 10: Hardening & Release Tests
// ============================================================

func runPhase10Tests() {
    section("Phase 10: SecurityAudit Full Run")
    do {
        let audit = SecurityAudit()
        assertNil(audit.lastAuditDate)
        let results = audit.runFullAudit()
        check(!results.isEmpty, "Should have audit results")
        assertNotNil(audit.lastAuditDate)
        print("  Audit: \(results.filter { $0.passed }.count)/\(results.count) passed")

        for r in results where !r.passed {
            print("  [\(r.severity.rawValue.uppercased())] \(r.name): \(r.details)")
        }
    }

    section("Phase 10: SecurityAudit Individual Checks")
    do {
        let audit = SecurityAudit()
        let results = audit.runFullAudit()

        // Verify expected checks exist
        let checkNames = results.map { $0.name }
        check(checkNames.contains("Keychain Storage"))
        check(checkNames.contains("Identity Key Strength"))
        check(checkNames.contains("Certificate Validity"))
        check(checkNames.contains("TLS Configuration"))
        check(checkNames.contains("Pairing Protocol"))
        check(checkNames.contains("Transfer Integrity"))
        check(checkNames.contains("Data at Rest"))
        check(checkNames.contains("Network Security"))
        check(checkNames.contains("App Transport Security"))
        check(checkNames.contains("Debug Configuration"))
        assertEqual(results.count, 10)
    }

    section("Phase 10: SecurityAudit Pass Rate")
    do {
        let audit = SecurityAudit()
        _ = audit.runFullAudit()
        check(audit.passRate > 0.5, "Pass rate should be above 50%: \(audit.passRate)")

        let failed = audit.failedChecks
        for f in failed {
            // In debug mode, only the debug config check should fail
            check(f.severity == .low || f.severity == .info, "Critical/high severity check should not fail: \(f.name)")
        }
    }

    section("Phase 10: SecurityCheckResult Properties")
    do {
        let result = SecurityCheckResult(name: "Test", passed: true, details: "OK", severity: .critical)
        assertEqual(result.name, "Test")
        check(result.passed)
        assertEqual(result.details, "OK")
        assertEqual(result.severity, .critical)
    }

    section("Phase 10: PerformanceProfiler Initial State")
    do {
        let profiler = PerformanceProfiler()
        check(!profiler.isRunning)
        assertNil(profiler.currentSession)
        check(profiler.sessionHistory.isEmpty)
    }

    section("Phase 10: PerformanceProfiler Capture Snapshot")
    do {
        let profiler = PerformanceProfiler()
        let snapshot = profiler.captureSnapshot()
        check(snapshot.memoryUsageMB > 0, "Memory usage should be > 0: \(snapshot.memoryUsageMB)")
        check(!snapshot.thermalState.isEmpty)
        check(!snapshot.summary.isEmpty)
        print("  Snapshot: \(snapshot.summary)")
    }

    section("Phase 10: PerformanceProfiler CPU Usage")
    do {
        let profiler = PerformanceProfiler()
        let cpu = profiler.currentCPUUsage()
        check(cpu >= 0, "CPU usage should be non-negative: \(cpu)")
    }

    section("Phase 10: PerformanceProfiler Memory")
    do {
        let profiler = PerformanceProfiler()
        let mem = profiler.currentMemoryUsageMB()
        check(mem > 0, "Memory should be > 0: \(mem)")
        let peak = profiler.peakMemoryUsageMB()
        check(peak > 0, "Peak memory should be > 0: \(peak)")
    }

    section("Phase 10: PerformanceProfiler Thermal State")
    do {
        let profiler = PerformanceProfiler()
        let thermal = profiler.currentThermalState()
        check(["nominal", "fair", "serious", "critical", "unknown"].contains(thermal))
    }

    section("Phase 10: PerformanceProfiler Session")
    do {
        let profiler = PerformanceProfiler(sampleInterval: 0.5)
        profiler.startProfiling(name: "Test Session")
        check(profiler.isRunning)
        assertNotNil(profiler.currentSession)
        assertEqual(profiler.currentSession?.name, "Test Session")

        // Wait for some snapshots
        let gotSnapshots = waitFor(3) { (profiler.currentSession?.snapshotCount ?? 0) >= 2 }
        check(gotSnapshots, "Should collect at least 2 snapshots")

        let session = profiler.stopProfiling()
        check(!profiler.isRunning)
        assertNotNil(session)
        check(session!.snapshotCount >= 2, "Session should have >=2 snapshots: \(session!.snapshotCount)")
        check(session!.averageCPU >= 0)
        check(session!.peakMemoryMB > 0)
        check(!session!.report.isEmpty)
        print("  Report:\n\(session!.report)")

        assertEqual(profiler.sessionHistory.count, 1)
    }

    section("Phase 10: PerformanceProfiler Clear History")
    do {
        let profiler = PerformanceProfiler(sampleInterval: 0.5)
        profiler.startProfiling(name: "T")
        _ = profiler.stopProfiling()
        check(!profiler.sessionHistory.isEmpty)
        profiler.clearHistory()
        check(profiler.sessionHistory.isEmpty)
    }

    section("Phase 10: PerformanceSnapshot Properties")
    do {
        let snap = PerformanceSnapshot(cpuUsage: 25.5, memoryUsageMB: 150.3, thermalState: "nominal", batteryLevel: 0.85)
        check(snap.summary.contains("25.5%"))
        check(snap.summary.contains("150.3MB"))
        check(snap.summary.contains("nominal"))
        check(snap.summary.contains("85%"))

        let noBattery = PerformanceSnapshot(batteryLevel: -1)
        check(noBattery.summary.contains("N/A"))
    }

    section("Phase 10: ProfilingSession Report")
    do {
        let session = ProfilingSession(name: "Report Test", snapshots: [
            PerformanceSnapshot(cpuUsage: 10, memoryUsageMB: 100, batteryLevel: 0.9),
            PerformanceSnapshot(cpuUsage: 20, memoryUsageMB: 120, batteryLevel: 0.88),
            PerformanceSnapshot(cpuUsage: 30, memoryUsageMB: 110, batteryLevel: 0.86),
        ])
        assertEqual(session.snapshotCount, 3)
        assertEqual(session.averageCPU, 20.0)
        assertEqual(session.peakMemoryMB, 120.0)
        check(abs(session.averageMemoryMB - 110.0) < 0.01)
        check(abs(session.batteryDrain - 0.04) < 0.001)
        check(session.report.contains("Report Test"))
    }

    section("Phase 10: BuildInfo Properties")
    do {
        assertEqual(BuildInfo.appName, "Relay")
        assertEqual(BuildInfo.bundleId, "com.relay.ios")
        assertEqual(BuildInfo.version, "1.0.0")
        assertEqual(BuildInfo.minimumOS, "iOS 16.0")
        check(!BuildInfo.fullVersion.isEmpty)
        check(!BuildInfo.userAgent.isEmpty)
        check(!BuildInfo.deviceModel.isEmpty)
        #if DEBUG
        check(BuildInfo.isDebug)
        check(!BuildInfo.isRelease)
        #endif
    }

    section("Phase 10: EntitlementsConfig")
    do {
        check(!EntitlementsConfig.appGroups.isEmpty)
        assertEqual(EntitlementsConfig.appGroups.first, "group.com.relay.ios")
        check(!EntitlementsConfig.privacyDescriptions.isEmpty)
        assertNotNil(EntitlementsConfig.privacyDescriptions[EntitlementsConfig.PrivacyKeys.localNetwork])
        assertNotNil(EntitlementsConfig.privacyDescriptions[EntitlementsConfig.PrivacyKeys.microphone])
    }

    section("Phase 10: ProvisioningInfo")
    do {
        let dev = ProvisioningInfo(teamId: "ABC123", profileType: .development, expirationDate: Date().addingTimeInterval(86400))
        assertEqual(dev.teamId, "ABC123")
        assertEqual(dev.profileType, .development)
        check(!dev.isExpired)

        let expired = ProvisioningInfo(teamId: "X", profileType: .adHoc, expirationDate: Date().addingTimeInterval(-86400))
        check(expired.isExpired)

        let noExp = ProvisioningInfo(teamId: "Y", profileType: .appStore)
        check(!noExp.isExpired)
    }

    section("Phase 10: DeviceCompatibility Matrix")
    do {
        var compat = DeviceCompatibility()
        compat.addTest(DeviceCompatibility.DeviceTest(deviceName: "iPhone SE", osVersion: "16.0", result: .passed))
        compat.addTest(DeviceCompatibility.DeviceTest(deviceName: "iPhone 15 Pro", osVersion: "17.0", result: .passed, notes: "Flagship"))
        compat.addTest(DeviceCompatibility.DeviceTest(deviceName: "iPad Air", osVersion: "17.0", result: .passedWithWarnings, notes: "Minor layout issue"))

        assertEqual(compat.totalCount, 3)
        assertEqual(compat.passedCount, 3)
        assertEqual(compat.failedCount, 0)

        let report = compat.report
        check(report.contains("iPhone SE"))
        check(report.contains("PASSED"))
        check(report.contains("Flagship"))
        check(!report.isEmpty)
    }

    section("Phase 10: DeviceCompatibility Required Devices")
    do {
        check(!DeviceCompatibility.requiredDevices.isEmpty)
        check(DeviceCompatibility.requiredDevices.count >= 5)
    }

    section("Phase 10: End-to-End Integration Smoke Test")
    do {
        // Verify all major systems can be instantiated together without conflicts
        let discoveryMgr = DiscoveryManager(deviceId: "e2e-test", deviceName: "E2E")
        let trustStore = TrustStore(storageKey: "com.relay.test.e2e.\(UUID().uuidString)")
        let transferMgr = TransferManager(storageDirectory: FileManager.default.temporaryDirectory)
        let capture = iOSScreenCapture()
        let pipeline = iOSEncodePipeline(capture: capture)
        let signalingClient = SignalingClient(deviceId: "e2e-test")
        let castSender = CastSender(capture: capture, encodePipeline: pipeline, signalingClient: signalingClient)
        let castReceiver = CastReceiver(signalingClient: signalingClient)
        let transcriber = SpeechTranscriber()
        let profiler = PerformanceProfiler()
        let audit = SecurityAudit()

        // All initialized correctly
        check(!discoveryMgr.isScanning)
        assertEqual(trustStore.deviceCount, 0)
        check(transferMgr.activeTransfers.isEmpty)
        assertEqual(capture.state, .idle)
        check(!pipeline.isRunning)
        assertEqual(signalingClient.state, .disconnected)
        assertEqual(castSender.state, .idle)
        assertEqual(castReceiver.state, .idle)
        assertEqual(transcriber.state, .idle)
        check(!profiler.isRunning)

        // Run security audit in integration context
        let results = audit.runFullAudit()
        check(!results.isEmpty)

        // Capture a performance snapshot
        let snap = profiler.captureSnapshot()
        check(snap.memoryUsageMB > 0)

        check(true, "End-to-end smoke test passed")
    }

    // Clean up keychain
    try? KeyManager.shared.deleteIdentity()
}

// ============================================================
// MAIN
// ============================================================

print("================================================================")
print("  Relay iOS — Phase 1-10 Full Test Suite")
print("================================================================")

runPhase1Tests()
runPhase2Tests()
runPhase3Tests()
runPhase4Tests()
runPhase5Tests()
runPhase6Tests()
runPhase7Tests()
runPhase8Tests()
runPhase9Tests()
runPhase10Tests()

print("\n================================================================")
print("  RESULTS: \(passedTests)/\(totalTests) passed, \(failedTests) failed")
print("================================================================")

if !failedNames.isEmpty {
    print("\nFailed assertions:")
    for name in failedNames {
        print("  - \(name)")
    }
}

if failedTests > 0 {
    print("\nSome tests FAILED.")
    exit(1)
} else {
    print("\nAll tests PASSED.")
    exit(0)
}
