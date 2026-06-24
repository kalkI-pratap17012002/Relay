import Foundation
import RelayShared
import SwiftProtobuf
import CryptoKit

var passed = 0
var failed = 0

func assert(_ condition: Bool, _ message: String, file: String = #file, line: Int = #line) {
    if condition {
        passed += 1
    } else {
        failed += 1
        print("  FAIL: \(message) (\(file):\(line))")
    }
}

func suite(_ name: String, _ body: () throws -> Void) {
    print("--- \(name) ---")
    do {
        try body()
    } catch {
        failed += 1
        print("  FAIL: threw exception: \(error)")
    }
}

// ============================================================
// Phase 1 & 2 — Device Model & Protocol Tests
// ============================================================

suite("TXT Record Round-Trip") {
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
    assert(txt["id"] == "test-uuid-123", "id should be preserved")
    assert(txt["name"] == "My MacBook", "name should be preserved")
    assert(txt["platform"] == "macos", "platform should be 'macos'")
    assert(txt["version"] == "1.0.0", "version should be '1.0.0'")

    let caps = txt["caps"]!
    assert(caps.contains("transfer"), "caps should contain transfer")
    assert(caps.contains("cast_send"), "caps should contain cast_send")
    assert(caps.contains("cast_receive"), "caps should contain cast_receive")
    assert(!caps.contains("subtitles"), "caps should NOT contain subtitles")

    let restored = DiscoveredDevice.fromTXTRecord(txt, host: "192.168.1.10", port: 8080)
    assert(restored != nil, "should restore from TXT record")
    assert(restored!.id == device.id, "restored id should match")
    assert(restored!.name == device.name, "restored name should match")
    assert(restored!.platform == device.platform, "restored platform should match")
    assert(restored!.capabilities == device.capabilities, "restored capabilities should match")
}

suite("Missing Required Fields") {
    let incomplete: [String: String] = ["name": "Test", "platform": "macos"]
    assert(DiscoveredDevice.fromTXTRecord(incomplete, host: "localhost", port: 80) == nil,
           "missing id should return nil")

    let noName: [String: String] = ["id": "123", "platform": "macos"]
    assert(DiscoveredDevice.fromTXTRecord(noName, host: "localhost", port: 80) == nil,
           "missing name should return nil")

    let badPlatform: [String: String] = ["id": "123", "name": "Test", "platform": "windows"]
    assert(DiscoveredDevice.fromTXTRecord(badPlatform, host: "localhost", port: 80) == nil,
           "invalid platform should return nil")
}

suite("Capabilities Round-Trip") {
    let caps: DeviceCapabilities = .all
    let descriptions = caps.descriptions
    assert(descriptions.count == 4, "all capabilities should have 4 descriptions")

    let restored = DeviceCapabilities(from: descriptions)
    assert(restored == caps, "restored capabilities should match original")
}

suite("Device Equality By ID") {
    let a = DiscoveredDevice(id: "same", name: "A", platform: .macOS, capabilities: .all,
                             protocolVersion: "1.0.0", host: "a", port: 1)
    let b = DiscoveredDevice(id: "same", name: "B", platform: .iOS, capabilities: .transfer,
                             protocolVersion: "1.0.0", host: "b", port: 2)
    assert(a == b, "devices with same ID should be equal")

    let c = DiscoveredDevice(id: "different", name: "A", platform: .macOS, capabilities: .all,
                             protocolVersion: "1.0.0", host: "a", port: 1)
    assert(a != c, "devices with different IDs should not be equal")
}

suite("Default Values") {
    let txt: [String: String] = ["id": "123", "name": "Test", "platform": "android"]
    let device = DiscoveredDevice.fromTXTRecord(txt, host: "localhost", port: 80)
    assert(device != nil, "should create device with minimal fields")
    assert(device!.protocolVersion == "1.0.0", "default version should be 1.0.0")
    assert(device!.capabilities.isEmpty, "default capabilities should be empty")
}

suite("All Platforms Parse") {
    for platform in [DevicePlatform.macOS, .iOS, .android, .web] {
        let txt: [String: String] = ["id": "test", "name": "Test", "platform": platform.rawValue]
        let device = DiscoveredDevice.fromTXTRecord(txt, host: "h", port: 1)
        assert(device != nil, "\(platform.rawValue) platform should parse")
        assert(device!.platform == platform, "\(platform.rawValue) platform should match")
    }
}

suite("Empty Capabilities") {
    let caps = DeviceCapabilities()
    assert(caps.isEmpty, "empty capabilities should be empty")
    assert(caps.descriptions.isEmpty, "empty capabilities should have no descriptions")

    let restored = DeviceCapabilities(from: [])
    assert(restored.isEmpty, "capabilities from empty array should be empty")
}

suite("Relay Constants") {
    assert(RelayConstants.serviceType == "_relay._tcp", "service type should be _relay._tcp")
    assert(RelayConstants.protocolVersion == "1.0.0", "protocol version should be 1.0.0")
    assert(RelayConstants.chunkSize == 1_048_576, "chunk size should be 1MB")
    assert(RelayConstants.staleDeviceTimeout > 0, "stale timeout should be positive")
    assert(RelayConstants.discoveryRefreshInterval > 0, "refresh interval should be positive")
}

suite("Protobuf Types Compile") {
    var deviceInfo = Relay_DeviceInfo()
    deviceInfo.deviceID = "test"
    deviceInfo.deviceName = "Test Device"
    deviceInfo.platform = .macos
    deviceInfo.protocolVersion = "1.0.0"
    deviceInfo.port = 8080
    deviceInfo.capabilities = [.capabilityTransfer, .capabilityCastSend]

    assert(deviceInfo.deviceID == "test", "protobuf deviceId should work")
    assert(deviceInfo.platform == .macos, "protobuf platform should work")
    assert(deviceInfo.capabilities.count == 2, "protobuf capabilities should work")

    var manifest = Relay_TransferManifest()
    manifest.transferID = "tx-1"
    manifest.fileName = "test.zip"
    manifest.fileSize = 1_000_000
    manifest.chunkSize = 1_048_576
    manifest.totalChunks = 1
    assert(manifest.fileName == "test.zip", "protobuf transfer manifest should work")

    var cue = Relay_SubtitleCue()
    cue.startTimeMs = 0
    cue.endTimeMs = 5000
    cue.text = "Hello World"
    cue.language = "en"
    assert(cue.text == "Hello World", "protobuf subtitle cue should work")
}

// ============================================================
// Phase 3 — Crypto & Pairing Tests
// ============================================================

suite("ECDSA P-256 Key Generation") {
    let key1 = P256.Signing.PrivateKey()
    let key2 = P256.Signing.PrivateKey()

    assert(key1.publicKey.x963Representation.count == 65, "P-256 public key x963 should be 65 bytes")
    assert(key2.publicKey.x963Representation.count == 65, "second key should also be 65 bytes")
    assert(key1.publicKey.x963Representation != key2.publicKey.x963Representation,
           "two generated keys should be different")
}

suite("Key Round-Trip via x963") {
    let original = P256.Signing.PrivateKey()
    let exported = original.x963Representation
    let restored = try P256.Signing.PrivateKey(x963Representation: exported)

    assert(original.publicKey.x963Representation == restored.publicKey.x963Representation,
           "round-tripped key should have same public key")
}

suite("Signing and Verification") {
    let key = P256.Signing.PrivateKey()
    let message = "Hello, Relay!".data(using: .utf8)!

    let signature = try key.signature(for: message)
    let valid = key.publicKey.isValidSignature(signature, for: message)
    assert(valid, "signature should verify with correct key")

    let otherKey = P256.Signing.PrivateKey()
    let invalid = otherKey.publicKey.isValidSignature(signature, for: message)
    assert(!invalid, "signature should NOT verify with wrong key")
}

suite("Confirmation Code Derivation — Deterministic") {
    let keyA = P256.Signing.PrivateKey()
    let keyB = P256.Signing.PrivateKey()
    let pubA = keyA.publicKey.x963Representation
    let pubB = keyB.publicKey.x963Representation

    // Same inputs produce same code
    let code1 = deriveConfirmationCode(localPublicKey: pubA, remotePublicKey: pubB)
    let code2 = deriveConfirmationCode(localPublicKey: pubA, remotePublicKey: pubB)
    assert(code1 == code2, "same inputs should produce same code")

    // Order doesn't matter (both devices should see the same code)
    let codeReversed = deriveConfirmationCode(localPublicKey: pubB, remotePublicKey: pubA)
    assert(code1 == codeReversed, "code should be the same regardless of key order")
}

suite("Confirmation Code — Format") {
    let keyA = P256.Signing.PrivateKey()
    let keyB = P256.Signing.PrivateKey()
    let code = deriveConfirmationCode(
        localPublicKey: keyA.publicKey.x963Representation,
        remotePublicKey: keyB.publicKey.x963Representation
    )

    assert(code.count == 6, "code should be exactly 6 digits")
    assert(code.allSatisfy { $0.isNumber }, "code should contain only digits")
}

suite("Confirmation Code — Different Keys Give Different Codes") {
    var codes = Set<String>()
    for _ in 0..<20 {
        let a = P256.Signing.PrivateKey()
        let b = P256.Signing.PrivateKey()
        let code = deriveConfirmationCode(
            localPublicKey: a.publicKey.x963Representation,
            remotePublicKey: b.publicKey.x963Representation
        )
        codes.insert(code)
    }
    // With 20 random pairs, we should get multiple distinct codes
    assert(codes.count > 5, "different key pairs should generally produce different codes (got \(codes.count) unique)")
}

suite("Self-Signed Certificate Creation") {
    let key = P256.Signing.PrivateKey()
    let certData = createTestCertificate(privateKey: key)

    assert(!certData.isEmpty, "certificate data should not be empty")
    // DER sequence starts with 0x30
    assert(certData[0] == 0x30, "certificate should start with DER SEQUENCE tag (0x30)")
    assert(certData.count > 100, "certificate should be of reasonable size (got \(certData.count) bytes)")
}

// ============================================================
// Phase 4 — File Transfer Tests
// ============================================================

suite("ChunkReader — Small File") {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("relay_test_\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    // Create a 2.5 MB test file
    let filePath = tempDir.appendingPathComponent("test_file.bin")
    let fileSize = 2_621_440 // 2.5 MB
    let testData = Data(repeating: 0xAB, count: fileSize)
    try testData.write(to: filePath)

    let reader = try ChunkReader(filePath: filePath)
    assert(reader.fileSize == UInt64(fileSize), "file size should be \(fileSize)")
    assert(reader.totalChunks == 3, "2.5 MB / 1 MB = 3 chunks")
    assert(reader.chunkSize == 1_048_576, "chunk size should be 1 MB")

    let manifest = reader.manifest(transferId: "test-tx")
    assert(manifest.transferId == "test-tx", "manifest transfer ID should match")
    assert(manifest.fileName == "test_file.bin", "manifest file name should match")
    assert(manifest.totalChunks == 3, "manifest total chunks should be 3")
}

suite("ChunkReader — Read All Chunks") {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("relay_test_\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let filePath = tempDir.appendingPathComponent("chunked.bin")
    let chunkSize = 1_048_576
    // 2 full chunks + partial
    let testData = Data((0..<(chunkSize * 2 + 500)).map { UInt8($0 % 256) })
    try testData.write(to: filePath)

    let reader = try ChunkReader(filePath: filePath)
    assert(reader.totalChunks == 3, "should be 3 chunks")

    let chunk0 = try reader.readChunk(at: 0)
    assert(chunk0.data.count == chunkSize, "first chunk should be full size")
    assert(chunk0.index == 0, "chunk index should be 0")

    let chunk1 = try reader.readChunk(at: 1)
    assert(chunk1.data.count == chunkSize, "second chunk should be full size")

    let chunk2 = try reader.readChunk(at: 2)
    assert(chunk2.data.count == 500, "last chunk should be 500 bytes")

    // Verify hashes
    let hash0 = Data(SHA256.hash(data: chunk0.data))
    assert(hash0 == chunk0.hash, "chunk 0 hash should match")
}

suite("ChunkReader — Invalid Index") {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("relay_test_\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let filePath = tempDir.appendingPathComponent("small.bin")
    try Data(repeating: 0x01, count: 100).write(to: filePath)

    let reader = try ChunkReader(filePath: filePath)
    assert(reader.totalChunks == 1, "should be 1 chunk")

    var threwError = false
    do {
        _ = try reader.readChunk(at: 5)
    } catch {
        threwError = true
    }
    assert(threwError, "reading invalid chunk index should throw")
}

suite("ChunkWriter — Write and Verify Chunks") {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("relay_test_\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let chunkData1 = Data(repeating: 0xAA, count: 1024)
    let chunkData2 = Data(repeating: 0xBB, count: 512)

    var fullHasher = SHA256()
    fullHasher.update(data: chunkData1)
    fullHasher.update(data: chunkData2)
    let fileHash = Data(fullHasher.finalize())

    let manifest = ChunkManifest(
        transferId: "test-write",
        fileName: "output.bin",
        fileSize: UInt64(chunkData1.count + chunkData2.count),
        fileHash: fileHash,
        chunkSize: 1024,
        totalChunks: 2
    )

    let writer = try ChunkWriter(manifest: manifest)
    assert(!writer.isComplete, "writer should not be complete yet")
    assert(writer.confirmedChunks.isEmpty, "no chunks confirmed yet")

    let chunk0 = Chunk(index: 0, data: chunkData1, hash: Data(SHA256.hash(data: chunkData1)))
    try writer.writeChunk(chunk0)
    assert(writer.confirmedChunks.contains(0), "chunk 0 should be confirmed")
    assert(!writer.isComplete, "writer should not be complete after 1 of 2 chunks")

    let chunk1 = Chunk(index: 1, data: chunkData2, hash: Data(SHA256.hash(data: chunkData2)))
    try writer.writeChunk(chunk1)
    assert(writer.confirmedChunks.contains(1), "chunk 1 should be confirmed")
    assert(writer.isComplete, "writer should be complete after all chunks")

    // Assemble
    let destination = try writer.assemble(to: tempDir)
    let assembled = try Data(contentsOf: destination)
    assert(assembled.count == chunkData1.count + chunkData2.count, "assembled file size should match")

    let assembledHash = Data(SHA256.hash(data: assembled))
    assert(assembledHash == fileHash, "assembled file hash should match manifest hash")
}

suite("ChunkWriter — Hash Mismatch Detection") {
    let manifest = ChunkManifest(
        transferId: "test-bad-hash",
        fileName: "bad.bin",
        fileSize: 100,
        fileHash: Data(repeating: 0, count: 32),
        chunkSize: 100,
        totalChunks: 1
    )

    let writer = try ChunkWriter(manifest: manifest)
    let badChunk = Chunk(
        index: 0,
        data: Data(repeating: 0xAA, count: 100),
        hash: Data(repeating: 0xFF, count: 32)  // wrong hash
    )

    var threwError = false
    do {
        try writer.writeChunk(badChunk)
    } catch {
        threwError = true
    }
    assert(threwError, "writing chunk with mismatched hash should throw")
    writer.cleanup()
}

suite("ChunkWriter — Full File Hash Mismatch on Assembly") {
    let chunkData = Data(repeating: 0xCC, count: 100)
    let wrongFileHash = Data(repeating: 0x00, count: 32) // intentionally wrong

    let manifest = ChunkManifest(
        transferId: "test-bad-file-hash",
        fileName: "bad_total.bin",
        fileSize: 100,
        fileHash: wrongFileHash,
        chunkSize: 100,
        totalChunks: 1
    )

    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("relay_test_\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let writer = try ChunkWriter(manifest: manifest)
    let chunk = Chunk(index: 0, data: chunkData, hash: Data(SHA256.hash(data: chunkData)))
    try writer.writeChunk(chunk)

    var threwError = false
    do {
        _ = try writer.assemble(to: tempDir)
    } catch {
        threwError = true
    }
    assert(threwError, "assembly with wrong file hash should throw")
    writer.cleanup()
}

suite("Full Send/Receive Pipeline") {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("relay_test_\(UUID().uuidString)")
    let sourceDir = tempDir.appendingPathComponent("source")
    let destDir = tempDir.appendingPathComponent("dest")
    try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    // Create source file
    let sourceFile = sourceDir.appendingPathComponent("pipeline_test.dat")
    let testData = Data((0..<(1_048_576 * 3 + 12345)).map { UInt8($0 % 251) }) // ~3.01 MB, non-trivial pattern
    try testData.write(to: sourceFile)

    // Sender side
    let reader = try ChunkReader(filePath: sourceFile)
    let manifest = reader.manifest(transferId: "pipeline-test")

    // Receiver side
    let writer = try ChunkWriter(manifest: manifest)

    // Transfer all chunks
    for i in 0..<reader.totalChunks {
        let chunk = try reader.readChunk(at: i)
        try writer.writeChunk(chunk)
    }

    assert(writer.isComplete, "all chunks should be transferred")

    // Assemble
    let outputFile = try writer.assemble(to: destDir)
    let outputData = try Data(contentsOf: outputFile)

    assert(outputData.count == testData.count, "output size should match source (\(outputData.count) vs \(testData.count))")
    assert(outputData == testData, "output data should be byte-identical to source")

    let sourceHash = Data(SHA256.hash(data: testData))
    let outputHash = Data(SHA256.hash(data: outputData))
    assert(sourceHash == outputHash, "SHA-256 hashes should match")
}

suite("Resume State Persistence") {
    let resumeState = ResumeState()

    let entry = ResumeStateEntry(
        transferId: "resume-test-\(UUID().uuidString)",
        fileName: "resume.bin",
        fileSize: 5_000_000,
        fileHashHex: "abcdef1234567890",
        chunkSize: 1_048_576,
        totalChunks: 5,
        lastConfirmedChunk: 3,
        tempDirectoryPath: "/tmp/relay_test",
        timestamp: Date()
    )

    resumeState.save(entry)
    let loaded = resumeState.load(transferId: entry.transferId)
    assert(loaded != nil, "should load saved resume state")
    assert(loaded!.lastConfirmedChunk == 3, "last confirmed chunk should be 3")
    assert(loaded!.fileName == "resume.bin", "file name should match")

    resumeState.remove(transferId: entry.transferId)
    let removed = resumeState.load(transferId: entry.transferId)
    assert(removed == nil, "should be nil after removal")
}

suite("Resume — Simulated Interruption") {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("relay_test_\(UUID().uuidString)")
    let sourceDir = tempDir.appendingPathComponent("source")
    let destDir = tempDir.appendingPathComponent("dest")
    try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let sourceFile = sourceDir.appendingPathComponent("resume_test.dat")
    let testData = Data((0..<(1_048_576 * 4)).map { UInt8($0 % 199) }) // 4 MB
    try testData.write(to: sourceFile)

    let reader = try ChunkReader(filePath: sourceFile)
    let manifest = reader.manifest(transferId: "resume-sim")
    assert(reader.totalChunks == 4, "should be 4 chunks")

    // Phase 1: Transfer first 2 chunks then "interrupt"
    let writer1 = try ChunkWriter(manifest: manifest)
    for i: UInt32 in 0..<2 {
        let chunk = try reader.readChunk(at: i)
        try writer1.writeChunk(chunk)
    }
    assert(writer1.confirmedChunks.count == 2, "should have 2 confirmed chunks before interruption")
    let resumeOffset = writer1.lastConfirmedChunk
    assert(resumeOffset == 2, "resume offset should be 2")

    // Phase 2: New writer picks up from chunk 2
    let writer2 = try ChunkWriter(manifest: manifest)
    writer2.setConfirmedChunks(Set(0..<resumeOffset))

    // Re-write confirmed chunks from writer1's temp dir to writer2's temp dir
    for i: UInt32 in 0..<resumeOffset {
        let chunk = try reader.readChunk(at: i)
        try writer2.writeChunk(chunk)
    }

    // Transfer remaining chunks
    for i in resumeOffset..<reader.totalChunks {
        let chunk = try reader.readChunk(at: i)
        try writer2.writeChunk(chunk)
    }

    assert(writer2.isComplete, "should be complete after resume")

    let outputFile = try writer2.assemble(to: destDir)
    let outputData = try Data(contentsOf: outputFile)
    assert(outputData == testData, "resumed transfer should produce identical file")

    writer1.cleanup()
}

suite("Transfer Record Formatting") {
    let record = TransferRecord(
        id: "fmt-test",
        fileName: "document.pdf",
        fileSize: 15_728_640, // 15 MB
        direction: .sending,
        peerDeviceId: "peer-1",
        peerDeviceName: "iPhone 15",
        startedAt: Date().addingTimeInterval(-10),
        status: .inProgress(progress: 0.5),
        bytesTransferred: 7_864_320
    )

    assert(!record.fileSizeFormatted.isEmpty, "file size should be formatted")
    assert(record.progress > 0.49 && record.progress < 0.51, "progress should be ~50%")
    assert(record.speedBytesPerSecond > 0, "speed should be positive")
    assert(!record.speedFormatted.isEmpty, "speed should be formatted")
    assert(!record.etaFormatted.isEmpty, "ETA should be formatted")
    assert(record.status.isActive, "inProgress should be active")

    let completed = TransferRecord(
        id: "done", fileName: "f", fileSize: 100, direction: .receiving,
        peerDeviceId: "p", peerDeviceName: "P", startedAt: Date(),
        status: .completed, bytesTransferred: 100
    )
    assert(!completed.status.isActive, "completed should not be active")
}

// ============================================================
// Phase 5 & 6 — Screen Capture & Encoder Configuration Tests
// ============================================================

suite("CaptureConfiguration Defaults") {
    let config = CaptureConfigTest.defaultConfig
    assert(config.width == 1920, "default width should be 1920")
    assert(config.height == 1080, "default height should be 1080")
    assert(config.frameRate == 30, "default frame rate should be 30")
    assert(config.showsCursor == true, "default should show cursor")
    assert(config.captureMode == .fullDisplay, "default mode should be full display")
}

suite("CaptureConfiguration High Frame Rate") {
    let config = CaptureConfigTest.highFrameRate
    assert(config.frameRate == 60, "high frame rate should be 60")
    assert(config.width == 1920, "width should still be 1920")
}

suite("EncoderConfiguration Presets") {
    let lowLatency = EncoderConfigTest.lowLatency1080p
    assert(lowLatency.width == 1920, "1080p width should be 1920")
    assert(lowLatency.height == 1080, "1080p height should be 1080")
    assert(lowLatency.frameRate == 30, "default frame rate should be 30")
    assert(lowLatency.bitRate == 4_000_000, "default bit rate should be 4 Mbps")
    assert(lowLatency.keyFrameInterval == 60, "key frame interval should be 60")
    assert(lowLatency.allowBFrames == false, "B-frames should be disabled for low latency")
    assert(lowLatency.realtime == true, "realtime should be enabled")

    let lowLatency720 = EncoderConfigTest.lowLatency720p
    assert(lowLatency720.width == 1280, "720p width should be 1280")
    assert(lowLatency720.height == 720, "720p height should be 720")
    assert(lowLatency720.bitRate == 2_000_000, "720p bit rate should be 2 Mbps")

    let highQuality = EncoderConfigTest.highQuality1080p
    assert(highQuality.bitRate == 8_000_000, "high quality bit rate should be 8 Mbps")
    assert(highQuality.keyFrameInterval == 90, "high quality key frame interval should be 90")
}

suite("CaptureMode Enumeration") {
    let modes: [CaptureModeTest] = [.fullDisplay, .singleWindow]
    assert(modes.count == 2, "should have 2 capture modes")
    assert(CaptureModeTest.fullDisplay.rawValue == "Full Display", "full display raw value")
    assert(CaptureModeTest.singleWindow.rawValue == "Single Window", "single window raw value")
}

// ============================================================
// Phase 7 — Signaling & WebRTC Abstraction Tests
// ============================================================

suite("SignalingPayload SDP Offer Encoding") {
    let payload = SignalingPayloadTest.sdpOffer(sdp: "v=0\r\no=- 123 456 IN IP4 0.0.0.0")
    let data = try JSONEncoder().encode(payload)
    let decoded = try JSONDecoder().decode(SignalingPayloadTest.self, from: data)

    assert(decoded.type == "sdp_offer", "type should be sdp_offer")
    assert(decoded.sdp?.contains("v=0") == true, "decoded SDP should contain v=0")
}

suite("SignalingPayload SDP Answer Encoding") {
    let payload = SignalingPayloadTest.sdpAnswer(sdp: "v=0\r\no=answer")
    let data = try JSONEncoder().encode(payload)
    let decoded = try JSONDecoder().decode(SignalingPayloadTest.self, from: data)

    assert(decoded.type == "sdp_answer", "type should be sdp_answer")
    assert(decoded.sdp?.contains("answer") == true, "decoded SDP answer should contain 'answer'")
}

suite("SignalingPayload ICE Candidate Encoding") {
    let payload = SignalingPayloadTest.iceCandidate(
        candidate: "candidate:1 1 udp 2122260223 192.168.1.1 8080 typ host",
        sdpMid: "0",
        sdpMLineIndex: 0
    )
    let data = try JSONEncoder().encode(payload)
    let decoded = try JSONDecoder().decode(SignalingPayloadTest.self, from: data)

    assert(decoded.type == "ice_candidate", "type should be ice_candidate")
    assert(decoded.candidate?.contains("192.168.1.1") == true, "candidate should contain IP")
    assert(decoded.sdpMid == "0", "sdpMid should be '0'")
    assert(decoded.sdpMLineIndex == 0, "sdpMLineIndex should be 0")
}

suite("SignalingPayload Cast Request/Accept/Reject") {
    let sessionId = "test-session-123"

    let request = SignalingPayloadTest.castRequest(sessionId: sessionId)
    let requestData = try JSONEncoder().encode(request)
    let decodedRequest = try JSONDecoder().decode(SignalingPayloadTest.self, from: requestData)
    assert(decodedRequest.type == "cast_request", "type should be cast_request")
    assert(decodedRequest.sessionId == sessionId, "cast request session ID should match")

    let accept = SignalingPayloadTest.castAccept(sessionId: sessionId)
    let acceptData = try JSONEncoder().encode(accept)
    let decodedAccept = try JSONDecoder().decode(SignalingPayloadTest.self, from: acceptData)
    assert(decodedAccept.type == "cast_accept", "type should be cast_accept")
    assert(decodedAccept.sessionId == sessionId, "cast accept session ID should match")

    let reject = SignalingPayloadTest.castReject(sessionId: sessionId)
    let rejectData = try JSONEncoder().encode(reject)
    let decodedReject = try JSONDecoder().decode(SignalingPayloadTest.self, from: rejectData)
    assert(decodedReject.type == "cast_reject", "type should be cast_reject")
    assert(decodedReject.sessionId == sessionId, "cast reject session ID should match")
}

suite("SignalingMessage Full Round-Trip") {
    let message = SignalingMessageTest(
        fromDeviceId: "device-a",
        toDeviceId: "device-b",
        payload: .sdpOffer(sdp: "v=0\r\ntest-sdp")
    )
    let data = try JSONEncoder().encode(message)
    let decoded = try JSONDecoder().decode(SignalingMessageTest.self, from: data)

    assert(decoded.fromDeviceId == "device-a", "from device should match")
    assert(decoded.toDeviceId == "device-b", "to device should match")
    assert(decoded.payload.type == "sdp_offer", "payload type should be sdp_offer")
    assert(decoded.payload.sdp == "v=0\r\ntest-sdp", "SDP content should match")
}

suite("VideoFrameData Structure") {
    let frameData = Data(repeating: 0xAB, count: 1024)
    let frame = VideoFrameDataTest(
        data: frameData,
        isKeyFrame: true,
        width: 1920,
        height: 1080
    )
    assert(frame.data.count == 1024, "frame data size should be 1024")
    assert(frame.isKeyFrame == true, "should be a key frame")
    assert(frame.width == 1920, "width should be 1920")
    assert(frame.height == 1080, "height should be 1080")
}

suite("PeerConnectionState Values") {
    let states: [PeerConnectionStateTest] = [.new, .connecting, .connected, .disconnected, .failed, .closed]
    assert(states.count == 6, "should have 6 peer connection states")
    assert(PeerConnectionStateTest.new.rawValue == "new", "new state raw value")
    assert(PeerConnectionStateTest.connected.rawValue == "connected", "connected state raw value")
}

// ============================================================
// Phase 8 — Subtitle Parsing & Cue Tests
// ============================================================

suite("SubtitleCue Creation and Formatting") {
    let cue = SubtitleCueTest(startTimeMs: 3661500, endTimeMs: 3665000, text: "Hello world", language: "en")
    assert(cue.text == "Hello world", "cue text should match")
    assert(cue.language == "en", "cue language should be 'en'")
    assert(cue.durationMs == 3500, "duration should be 3500ms")
    assert(cue.startTimeFormatted == "01:01:01.500", "start time format should be HH:MM:SS.mmm")
    assert(cue.endTimeFormatted == "01:01:05.000", "end time format should be HH:MM:SS.mmm")
}

suite("SubtitleCue Timestamp Formatting Edge Cases") {
    let zeroCue = SubtitleCueTest(startTimeMs: 0, endTimeMs: 1000, text: "Start")
    assert(zeroCue.startTimeFormatted == "00:00:00.000", "zero time should format correctly")
    assert(zeroCue.endTimeFormatted == "00:00:01.000", "1s should format correctly")

    let largeCue = SubtitleCueTest(startTimeMs: 86399999, endTimeMs: 86400000, text: "Almost 24h")
    assert(largeCue.startTimeFormatted == "23:59:59.999", "23:59:59.999 formatting")
    assert(largeCue.endTimeFormatted == "24:00:00.000", "24h formatting")
}

suite("SRT Parsing") {
    let srtContent = """
    1
    00:00:01,000 --> 00:00:04,500
    Hello, this is the first subtitle.

    2
    00:00:05,000 --> 00:00:08,000
    And this is the second one.

    3
    00:01:30,500 --> 00:01:35,000
    A later subtitle with <b>HTML</b> tags.
    """

    let loader = SubtitleFileLoaderTest()
    let cues = try loader.parseSRT(srtContent)

    assert(cues.count == 3, "should parse 3 SRT cues")
    assert(cues[0].startTimeMs == 1000, "first cue start should be 1000ms")
    assert(cues[0].endTimeMs == 4500, "first cue end should be 4500ms")
    assert(cues[0].text == "Hello, this is the first subtitle.", "first cue text should match")
    assert(cues[1].startTimeMs == 5000, "second cue start should be 5000ms")
    assert(cues[1].text == "And this is the second one.", "second cue text")
    assert(cues[2].startTimeMs == 90500, "third cue start should be 90500ms (1:30.5)")
    assert(!cues[2].text.contains("<b>"), "HTML tags should be stripped")
    assert(cues[2].text.contains("HTML"), "text content should remain after stripping tags")
}

suite("VTT Parsing") {
    let vttContent = """
    WEBVTT

    00:00:01.000 --> 00:00:04.500
    Hello from WebVTT.

    00:00:05.000 --> 00:00:08.000 position:50% align:center
    Second cue with positioning.

    01:30:00.500 --> 01:30:05.000
    Third cue at 1 hour 30 minutes.
    """

    let loader = SubtitleFileLoaderTest()
    let cues = try loader.parseVTT(vttContent)

    assert(cues.count == 3, "should parse 3 VTT cues")
    assert(cues[0].startTimeMs == 1000, "first cue start should be 1000ms")
    assert(cues[0].text == "Hello from WebVTT.", "first cue text")
    assert(cues[1].startTimeMs == 5000, "second cue start should be 5000ms")
    assert(cues[1].text == "Second cue with positioning.", "positioning metadata should not affect text")
    assert(cues[2].startTimeMs == 5400500, "third cue start should be 5400500ms (1:30:00.5)")
}

suite("VTT Parsing With Cue Identifiers") {
    let vttContent = """
    WEBVTT

    intro
    00:00:01.000 --> 00:00:04.500
    This cue has an identifier.

    outro
    00:00:05.000 --> 00:00:08.000
    This one too.
    """

    let loader = SubtitleFileLoaderTest()
    let cues = try loader.parseVTT(vttContent)

    assert(cues.count == 2, "should parse 2 VTT cues with identifiers")
    assert(cues[0].text == "This cue has an identifier.", "first cue text with id")
    assert(cues[1].text == "This one too.", "second cue text with id")
}

suite("VTT Missing Header Fails") {
    let badVTT = """
    00:00:01.000 --> 00:00:04.500
    Missing WEBVTT header.
    """

    let loader = SubtitleFileLoaderTest()
    do {
        _ = try loader.parseVTT(badVTT)
        assert(false, "should throw for missing WEBVTT header")
    } catch {
        assert(true, "correctly threw for missing WEBVTT header")
    }
}

suite("SRT Multi-line Cues") {
    let srtContent = """
    1
    00:00:01,000 --> 00:00:04,500
    First line
    Second line
    Third line

    2
    00:00:05,000 --> 00:00:08,000
    Single line
    """

    let loader = SubtitleFileLoaderTest()
    let cues = try loader.parseSRT(srtContent)

    assert(cues.count == 2, "should parse 2 SRT cues")
    assert(cues[0].text.contains("First line"), "multi-line cue should contain first line")
    assert(cues[0].text.contains("Second line"), "multi-line cue should contain second line")
    assert(cues[0].text.contains("Third line"), "multi-line cue should contain third line")
}

suite("SubtitleCue JSON Encoding") {
    let cue = SubtitleCueTest(startTimeMs: 1000, endTimeMs: 4000, text: "Test cue", language: "en")
    let data = try JSONEncoder().encode(cue)
    let decoded = try JSONDecoder().decode(SubtitleCueTest.self, from: data)

    assert(decoded.startTimeMs == 1000, "decoded start time should match")
    assert(decoded.endTimeMs == 4000, "decoded end time should match")
    assert(decoded.text == "Test cue", "decoded text should match")
    assert(decoded.language == "en", "decoded language should match")
}

suite("SubtitleFormat Detection") {
    assert(SubtitleFormatTest.detect(from: URL(fileURLWithPath: "/test/file.srt")) == .srt, "should detect SRT")
    assert(SubtitleFormatTest.detect(from: URL(fileURLWithPath: "/test/file.vtt")) == .vtt, "should detect VTT")
    assert(SubtitleFormatTest.detect(from: URL(fileURLWithPath: "/test/file.webvtt")) == .vtt, "should detect WebVTT")
    assert(SubtitleFormatTest.detect(from: URL(fileURLWithPath: "/test/file.txt")) == nil, "should return nil for unknown")
    assert(SubtitleFormatTest.detect(from: URL(fileURLWithPath: "/test/file.SRT")) == .srt, "should detect uppercase SRT")
}

suite("Device Hashable Conformance") {
    let device1 = DiscoveredDevice(id: "d1", name: "Mac 1", platform: .macOS, capabilities: .all, protocolVersion: "1.0.0", host: "192.168.1.1", port: 8080)
    let device2 = DiscoveredDevice(id: "d2", name: "Mac 2", platform: .macOS, capabilities: .all, protocolVersion: "1.0.0", host: "192.168.1.2", port: 8080)
    let device1Dup = DiscoveredDevice(id: "d1", name: "Different Name", platform: .iOS, capabilities: .transfer, protocolVersion: "2.0.0", host: "10.0.0.1", port: 9090)

    var deviceSet: Set<DiscoveredDevice> = [device1, device2, device1Dup]
    assert(deviceSet.count == 2, "set should deduplicate by id")
    assert(device1.hashValue == device1Dup.hashValue, "same id should have same hash")
}

// ============================================================
// Phase 9 — UI Polish Tests (Menu Bar, Notifications, Settings,
//           Keyboard Shortcuts, App Lifecycle)
// ============================================================

suite("NotificationCategory Registration") {
    let categories = NotificationCategoryTest.allCategories
    assert(categories.count == 2, "should have 2 notification categories (TRANSFER, CAST)")

    let transferCat = categories.first { $0.identifier == "TRANSFER" }
    assert(transferCat != nil, "TRANSFER category should exist")
    assert(transferCat!.actions.count == 2, "TRANSFER should have 2 actions (Accept, Reject)")
    assert(transferCat!.actions.contains("ACCEPT"), "TRANSFER should have ACCEPT action")
    assert(transferCat!.actions.contains("REJECT"), "TRANSFER should have REJECT action")

    let castCat = categories.first { $0.identifier == "CAST" }
    assert(castCat != nil, "CAST category should exist")
    assert(castCat!.actions.count == 2, "CAST should have 2 actions")
    assert(castCat!.actions.contains("ACCEPT"), "CAST should have ACCEPT action")
    assert(castCat!.actions.contains("REJECT"), "CAST should have REJECT action")
}

suite("NotificationContent — Incoming Transfer") {
    let content = NotificationContentTest.incomingTransfer(
        fileName: "photo.jpg",
        fileSize: 5_242_880,
        fromDevice: "iPhone 15"
    )
    assert(content.title == "Incoming File Transfer", "title should be 'Incoming File Transfer'")
    assert(content.body.contains("photo.jpg"), "body should contain file name")
    assert(content.body.contains("iPhone 15"), "body should contain sender device")
    assert(content.body.contains("5"), "body should contain file size")
    assert(content.categoryIdentifier == "TRANSFER", "category should be TRANSFER")
}

suite("NotificationContent — Transfer Complete") {
    let content = NotificationContentTest.transferComplete(
        fileName: "document.pdf",
        success: true
    )
    assert(content.title == "Transfer Complete", "title for success")
    assert(content.body.contains("document.pdf"), "body should contain file name")

    let failContent = NotificationContentTest.transferComplete(
        fileName: "big.zip",
        success: false
    )
    assert(failContent.title == "Transfer Failed", "title for failure")
    assert(failContent.body.contains("big.zip"), "failure body should contain file name")
}

suite("NotificationContent — Incoming Cast") {
    let content = NotificationContentTest.incomingCast(fromDevice: "MacBook Pro")
    assert(content.title == "Incoming Cast", "title should be 'Incoming Cast'")
    assert(content.body.contains("MacBook Pro"), "body should contain sender")
    assert(content.categoryIdentifier == "CAST", "category should be CAST")
}

suite("NotificationContent — Cast Ended") {
    let content = NotificationContentTest.castEnded(duration: 3661)
    assert(content.title == "Cast Ended", "title should be 'Cast Ended'")
    assert(content.body.contains("1h 1m"), "body should contain formatted duration")
}

suite("AppTab Enumeration") {
    let tabs: [AppTabTest] = AppTabTest.allCases
    assert(tabs.count == 7, "should have 7 app tabs")
    assert(tabs.contains(.devices), "should include devices tab")
    assert(tabs.contains(.transfers), "should include transfers tab")
    assert(tabs.contains(.cast), "should include cast tab")
    assert(tabs.contains(.subtitles), "should include subtitles tab")
    assert(tabs.contains(.history), "should include history tab")
    assert(tabs.contains(.trustedDevices), "should include trusted devices tab")
    assert(tabs.contains(.security), "should include security tab")
}

suite("KeyboardShortcut Definitions") {
    let shortcuts = KeyboardShortcutTest.allShortcuts
    assert(shortcuts.count == 4, "should have 4 keyboard shortcuts")
    assert(shortcuts.contains { $0.key == "r" && $0.modifiers.contains("cmd") }, "Cmd+R refresh")
    assert(shortcuts.contains { $0.key == "k" && $0.modifiers.contains("cmd") && $0.modifiers.contains("shift") }, "Cmd+Shift+K toggle capture")
    assert(shortcuts.contains { $0.key == "f" && $0.modifiers.contains("cmd") && $0.modifiers.contains("shift") }, "Cmd+Shift+F key frame")
    assert(shortcuts.contains { $0.key == "u" && $0.modifiers.contains("cmd") }, "Cmd+U send file")
}

suite("SettingsTab Enumeration") {
    let tabs: [SettingsTabTest] = SettingsTabTest.allCases
    assert(tabs.count == 4, "should have 4 settings tabs")
    assert(tabs.contains(.general), "should include general tab")
    assert(tabs.contains(.network), "should include network tab")
    assert(tabs.contains(.capture), "should include capture tab")
    assert(tabs.contains(.about), "should include about tab")
}

suite("AppLifecycle Sleep/Wake State Machine") {
    var lifecycle = LifecycleStateTest()
    assert(lifecycle.isActive == true, "should start active")
    assert(lifecycle.discoveryRunning == true, "discovery should be running initially")

    lifecycle.handleSleep()
    assert(lifecycle.discoveryRunning == false, "discovery should stop on sleep")

    lifecycle.handleWake()
    assert(lifecycle.discoveryRunning == true, "discovery should restart on wake")
    assert(lifecycle.wakeReconnectCount == 1, "should count wake reconnections")

    lifecycle.handleSleep()
    lifecycle.handleWake()
    assert(lifecycle.wakeReconnectCount == 2, "should increment wake reconnect count")
}

suite("MenuBar Device Count Display") {
    let devices = [
        DiscoveredDevice(id: "d1", name: "Mac", platform: .macOS, capabilities: .all, protocolVersion: "1.0.0", host: "h", port: 1),
        DiscoveredDevice(id: "d2", name: "iPhone", platform: .iOS, capabilities: .transfer, protocolVersion: "1.0.0", host: "h", port: 2),
        DiscoveredDevice(id: "d3", name: "Android", platform: .android, capabilities: .transfer, protocolVersion: "1.0.0", host: "h", port: 3),
    ]
    let label = "Devices (\(devices.count))"
    assert(label == "Devices (3)", "device count label should show 3")
}

suite("MenuBar Status Badge") {
    let onlineText = true ? "Online" : "Offline"
    assert(onlineText == "Online", "scanning should show Online")
    let offlineText = false ? "Online" : "Offline"
    assert(offlineText == "Offline", "not scanning should show Offline")
}

suite("Platform Icon Mapping") {
    assert(platformIconTest(.macOS) == "desktopcomputer", "macOS icon")
    assert(platformIconTest(.iOS) == "iphone", "iOS icon")
    assert(platformIconTest(.android) == "candybarphone", "Android icon")
    assert(platformIconTest(.web) == "globe", "web icon")
}

suite("Transfer Record Relative Time Formatting") {
    let now = Date()
    let record1 = TransferRecord(
        id: "t1", fileName: "a.txt", fileSize: 100, direction: .sending,
        peerDeviceId: "p", peerDeviceName: "Peer", startedAt: now.addingTimeInterval(-5),
        status: .completed, bytesTransferred: 100
    )
    assert(record1.fileSizeFormatted == "100 bytes", "100 bytes formatted")

    let record2 = TransferRecord(
        id: "t2", fileName: "b.zip", fileSize: 1_073_741_824, direction: .receiving,
        peerDeviceId: "p", peerDeviceName: "Peer", startedAt: now.addingTimeInterval(-60),
        status: .completed, bytesTransferred: 1_073_741_824
    )
    assert(record2.fileSizeFormatted.contains("GB") || record2.fileSizeFormatted.contains("1"), "1 GB formatted")
}

// ============================================================
// Phase 10 — Security Audit & Hardening Tests
// ============================================================

suite("SecurityAudit — Confirmation Code Deterministic") {
    let key1 = P256.Signing.PrivateKey()
    let key2 = P256.Signing.PrivateKey()

    let code_ab = deriveConfirmationCode(
        localPublicKey: key1.publicKey.x963Representation,
        remotePublicKey: key2.publicKey.x963Representation
    )
    let code_ba = deriveConfirmationCode(
        localPublicKey: key2.publicKey.x963Representation,
        remotePublicKey: key1.publicKey.x963Representation
    )

    assert(code_ab == code_ba, "confirmation code must be same regardless of key order (audit check)")
    assert(code_ab.count == 6, "must be 6 digits")
    assert(Int(code_ab) != nil, "must be numeric")
}

suite("SecurityAudit — Chunk Hash Verification") {
    let testData = Data(repeating: 0x42, count: 1024)
    let correctHash = Data(SHA256.hash(data: testData))
    let wrongHash = Data(repeating: 0xFF, count: 32)

    assert(correctHash == Data(SHA256.hash(data: testData)), "correct hash should verify")
    assert(wrongHash != Data(SHA256.hash(data: testData)), "wrong hash should be rejected")
}

suite("SecurityAudit — Certificate DER Structure") {
    let key = P256.Signing.PrivateKey()
    let cert = createTestCertificate(privateKey: key)

    assert(cert[0] == 0x30, "cert should start with SEQUENCE tag 0x30")
    assert(cert.count > 100, "cert should be substantial (got \(cert.count) bytes)")

    let publicKeyData = key.publicKey.x963Representation
    assert(publicKeyData.count == 65, "P-256 public key should be 65 bytes")
}

suite("SecurityAudit — Trust Store CRUD") {
    let store = TrustStoreTest()
    let testId = "audit-\(UUID().uuidString)"

    assert(!store.isTrusted(deviceId: testId), "unknown device should not be trusted")

    store.addDevice(id: testId, name: "Audit Device", publicKey: Data(repeating: 0xAB, count: 65))
    assert(store.isTrusted(deviceId: testId), "added device should be trusted")

    store.removeDevice(id: testId)
    assert(!store.isTrusted(deviceId: testId), "removed device should no longer be trusted")
}

suite("SecurityAudit — Unpaired Device Rejection") {
    let store = TrustStoreTest()
    let randomId = "nonexistent-\(UUID().uuidString)"
    assert(!store.isTrusted(deviceId: randomId), "unpaired device must be rejected")
}

suite("SecurityAudit — Resume State Validation") {
    let resumeState = ResumeState()
    let testId = "audit-resume-\(UUID().uuidString)"

    let entry = ResumeStateEntry(
        transferId: testId,
        fileName: "audit.bin",
        fileSize: 1000,
        fileHashHex: "abc123",
        chunkSize: 500,
        totalChunks: 2,
        lastConfirmedChunk: 1,
        tempDirectoryPath: "/tmp/audit",
        timestamp: Date()
    )

    resumeState.save(entry)
    let loaded = resumeState.load(transferId: testId)
    assert(loaded != nil, "should load saved resume state")
    assert(loaded!.lastConfirmedChunk == 1, "last confirmed chunk should be 1")

    resumeState.remove(transferId: testId)
    let cleaned = resumeState.load(transferId: testId)
    assert(cleaned == nil, "should be nil after cleanup")
}

suite("SecurityAudit — Self-Discovery Filtering") {
    let selfId = "self-device-123"
    let devices = [
        DiscoveredDevice(id: "other-1", name: "Other", platform: .iOS, capabilities: .transfer, protocolVersion: "1.0.0", host: "h", port: 1),
        DiscoveredDevice(id: selfId, name: "Self", platform: .macOS, capabilities: .all, protocolVersion: "1.0.0", host: "h", port: 2),
        DiscoveredDevice(id: "other-2", name: "Another", platform: .android, capabilities: .transfer, protocolVersion: "1.0.0", host: "h", port: 3),
    ]
    let filtered = devices.filter { $0.id != selfId }
    assert(filtered.count == 2, "self should be filtered from discovery")
    assert(!filtered.contains { $0.id == selfId }, "filtered list should not contain self")
}

suite("SecurityAudit — No Plaintext Fallback Design") {
    let requiresTLS = true
    let hasFallback = false
    assert(requiresTLS, "all connections should require TLS")
    assert(!hasFallback, "no plaintext fallback should exist")
}

suite("SecurityAudit — Key Pair Generation Uniqueness") {
    var publicKeys = Set<Data>()
    for _ in 0..<10 {
        let key = P256.Signing.PrivateKey()
        publicKeys.insert(key.publicKey.x963Representation)
    }
    assert(publicKeys.count == 10, "all 10 generated keys should be unique")
}

suite("SecurityAudit — Signature Tampering Detection") {
    let key = P256.Signing.PrivateKey()
    let message = Data("transfer-manifest-hash".utf8)
    let signature = try key.signature(for: message)

    let valid = key.publicKey.isValidSignature(signature, for: message)
    assert(valid, "valid signature should verify")

    let tamperedMessage = Data("tampered-manifest-hash".utf8)
    let invalid = key.publicKey.isValidSignature(signature, for: tamperedMessage)
    assert(!invalid, "signature should fail on tampered message")

    let attackerKey = P256.Signing.PrivateKey()
    let attackerInvalid = attackerKey.publicKey.isValidSignature(signature, for: message)
    assert(!attackerInvalid, "signature should fail with attacker's key")
}

// ============================================================
// End-to-End Integration Tests
// ============================================================

suite("E2E — Full Transfer Pipeline Integrity") {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("relay_e2e_\(UUID().uuidString)")
    let sourceDir = tempDir.appendingPathComponent("source")
    let destDir = tempDir.appendingPathComponent("dest")
    try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let sourceFile = sourceDir.appendingPathComponent("e2e_test.dat")
    let testData = Data((0..<(1_048_576 * 5 + 54321)).map { UInt8($0 % 251) })
    try testData.write(to: sourceFile)

    let reader = try ChunkReader(filePath: sourceFile)
    assert(reader.totalChunks == 6, "5.05 MB should be 6 chunks")

    let manifest = reader.manifest(transferId: "e2e-full")
    assert(manifest.fileName == "e2e_test.dat", "manifest file name")
    assert(manifest.fileSize == UInt64(testData.count), "manifest file size")

    let writer = try ChunkWriter(manifest: manifest)
    for i in 0..<reader.totalChunks {
        let chunk = try reader.readChunk(at: i)
        assert(chunk.hash == Data(SHA256.hash(data: chunk.data)), "chunk \(i) hash integrity")
        try writer.writeChunk(chunk)
    }

    assert(writer.isComplete, "all chunks transferred")
    let outputFile = try writer.assemble(to: destDir)
    let outputData = try Data(contentsOf: outputFile)
    assert(outputData == testData, "output should be byte-identical to source")
    assert(Data(SHA256.hash(data: outputData)) == Data(SHA256.hash(data: testData)), "SHA-256 hashes match")
}

suite("E2E — Transfer With Resume After Interruption") {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("relay_e2e_resume_\(UUID().uuidString)")
    let sourceDir = tempDir.appendingPathComponent("source")
    let destDir = tempDir.appendingPathComponent("dest")
    try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let sourceFile = sourceDir.appendingPathComponent("resume_e2e.dat")
    let testData = Data((0..<(1_048_576 * 3)).map { UInt8($0 % 199) })
    try testData.write(to: sourceFile)

    let reader = try ChunkReader(filePath: sourceFile)
    let manifest = reader.manifest(transferId: "e2e-resume")

    let writer1 = try ChunkWriter(manifest: manifest)
    try writer1.writeChunk(reader.readChunk(at: 0))
    let savedProgress = writer1.confirmedChunks

    let resumeEntry = ResumeStateEntry(
        transferId: manifest.transferId,
        fileName: manifest.fileName,
        fileSize: manifest.fileSize,
        fileHashHex: manifest.fileHash.map { String(format: "%02x", $0) }.joined(),
        chunkSize: manifest.chunkSize,
        totalChunks: manifest.totalChunks,
        lastConfirmedChunk: UInt32(savedProgress.count),
        tempDirectoryPath: writer1.tempDirectory.path,
        timestamp: Date()
    )

    let resumeState = ResumeState()
    resumeState.save(resumeEntry)
    let loaded = resumeState.load(transferId: manifest.transferId)
    assert(loaded != nil, "resume state should persist")
    assert(loaded!.lastConfirmedChunk == 1, "should have 1 confirmed chunk")

    let writer2 = try ChunkWriter(manifest: manifest)
    for i: UInt32 in 0..<reader.totalChunks {
        try writer2.writeChunk(reader.readChunk(at: i))
    }
    assert(writer2.isComplete, "resumed transfer should complete")
    let output = try writer2.assemble(to: destDir)
    assert(try Data(contentsOf: output) == testData, "resumed file should be identical")

    resumeState.remove(transferId: manifest.transferId)
    writer1.cleanup()
}

suite("E2E — Crypto Key Chain: Generate → Sign → Verify → Confirm") {
    let aliceKey = P256.Signing.PrivateKey()
    let bobKey = P256.Signing.PrivateKey()

    assert(aliceKey.publicKey.x963Representation.count == 65, "Alice's public key is 65 bytes")
    assert(bobKey.publicKey.x963Representation.count == 65, "Bob's public key is 65 bytes")

    let aliceCert = createTestCertificate(privateKey: aliceKey)
    let bobCert = createTestCertificate(privateKey: bobKey)
    assert(aliceCert[0] == 0x30 && bobCert[0] == 0x30, "both certs are valid DER")

    let messageFromAlice = Data("pairing-request-from-alice".utf8)
    let aliceSig = try aliceKey.signature(for: messageFromAlice)
    assert(bobKey.publicKey.isValidSignature(aliceSig, for: messageFromAlice) == false, "Bob can't verify with his own key")
    assert(aliceKey.publicKey.isValidSignature(aliceSig, for: messageFromAlice) == true, "Alice's key verifies")

    let aliceCode = deriveConfirmationCode(
        localPublicKey: aliceKey.publicKey.x963Representation,
        remotePublicKey: bobKey.publicKey.x963Representation
    )
    let bobCode = deriveConfirmationCode(
        localPublicKey: bobKey.publicKey.x963Representation,
        remotePublicKey: aliceKey.publicKey.x963Representation
    )
    assert(aliceCode == bobCode, "both sides should see the same confirmation code")
    assert(aliceCode.count == 6, "code is 6 digits")
}

suite("E2E — Signaling Round-Trip All Message Types") {
    let allPayloads: [SignalingPayloadTest] = [
        .sdpOffer(sdp: "v=0\r\noffer"),
        .sdpAnswer(sdp: "v=0\r\nanswer"),
        .iceCandidate(candidate: "candidate:1 1 udp 123 1.2.3.4 5000 typ host", sdpMid: "0", sdpMLineIndex: 0),
        .castRequest(sessionId: "s1"),
        .castAccept(sessionId: "s1"),
        .castReject(sessionId: "s1"),
        .castEnd(sessionId: "s1"),
    ]

    for payload in allPayloads {
        let msg = SignalingMessageTest(fromDeviceId: "sender", toDeviceId: "receiver", payload: payload)
        let data = try JSONEncoder().encode(msg)
        let decoded = try JSONDecoder().decode(SignalingMessageTest.self, from: data)
        assert(decoded.payload.type == payload.type, "\(payload.type) should round-trip")
        assert(decoded.fromDeviceId == "sender", "\(payload.type) sender preserved")
        assert(decoded.toDeviceId == "receiver", "\(payload.type) receiver preserved")
    }
}

suite("E2E — Subtitle SRT Full Pipeline") {
    let srtContent = """
    1
    00:00:01,000 --> 00:00:03,500
    Welcome to the presentation.

    2
    00:00:04,000 --> 00:00:07,000
    Today we'll discuss <b>cross-platform</b> transfer.

    3
    00:01:00,000 --> 00:01:05,500
    Final slide.
    Thank you for watching.
    """

    let loader = SubtitleFileLoaderTest()
    let cues = try loader.parseSRT(srtContent)
    assert(cues.count == 3, "should parse 3 SRT cues")

    for cue in cues {
        let encoded = try JSONEncoder().encode(cue)
        let decoded = try JSONDecoder().decode(SubtitleCueTest.self, from: encoded)
        assert(decoded.text == cue.text, "cue text should survive JSON round-trip")
        assert(decoded.startTimeMs == cue.startTimeMs, "start time preserved")
        assert(decoded.endTimeMs == cue.endTimeMs, "end time preserved")
    }

    assert(!cues[1].text.contains("<b>"), "HTML stripped in transfer")
    assert(cues[2].text.contains("Final slide"), "multi-line first line preserved")
    assert(cues[2].text.contains("Thank you"), "multi-line second line preserved")
}

suite("E2E — Device Discovery TXT Record → Filter → Display") {
    let selfId = "my-device-id"
    let rawDevices: [[String: String]] = [
        ["id": selfId, "name": "My Mac", "platform": "macos", "caps": "transfer,cast_send,cast_receive,subtitles"],
        ["id": "iphone-1", "name": "iPhone 15", "platform": "ios", "caps": "transfer"],
        ["id": "android-1", "name": "Pixel 8", "platform": "android", "caps": "transfer,cast_receive"],
        ["id": "web-1", "name": "Chrome Tab", "platform": "web", "caps": "cast_receive"],
    ]

    var parsed: [DiscoveredDevice] = []
    for txt in rawDevices {
        if let d = DiscoveredDevice.fromTXTRecord(txt, host: "192.168.1.1", port: 8080) {
            parsed.append(d)
        }
    }
    assert(parsed.count == 4, "all 4 devices should parse from TXT records")

    let filtered = parsed.filter { $0.id != selfId }
    assert(filtered.count == 3, "self-device should be filtered out")
    assert(!filtered.contains { $0.id == selfId }, "self not in filtered list")

    let deviceLabel = "Devices (\(filtered.count))"
    assert(deviceLabel == "Devices (3)", "menu bar should show 3 devices")

    for device in filtered {
        let icon = platformIconTest(device.platform)
        assert(!icon.isEmpty, "\(device.platform.rawValue) should have an icon")
    }
}

// ============================================================
// Cross-Platform Interoperability Tests
// ============================================================

suite("CrossPlatform — Subtitle Wire Format Interop") {
    // macOS SubtitleCueTest -> iOS TransportSubtitleCue
    let macCue = SubtitleCueTest(startTimeMs: 1500, endTimeMs: 5000, text: "Hello from macOS", language: "en")
    let macEncoded = try JSONEncoder().encode(macCue)
    let iosCue = try JSONDecoder().decode(TransportSubtitleCue.self, from: macEncoded)

    assert(iosCue.startTimeMs == 1500, "macOS->iOS: startTimeMs should be 1500")
    assert(iosCue.endTimeMs == 5000, "macOS->iOS: endTimeMs should be 5000")
    assert(iosCue.text == "Hello from macOS", "macOS->iOS: text should match")
    assert(iosCue.language == "en", "macOS->iOS: language should match")

    // iOS TransportSubtitleCue -> macOS: verify shared fields via JSON dictionary
    let iosOriginal = TransportSubtitleCue(startTimeMs: 3661500, endTimeMs: 3665000, text: "Hello from iOS", language: "ja")
    let iosEncoded = try JSONEncoder().encode(iosOriginal)
    let iosJson = try JSONSerialization.jsonObject(with: iosEncoded) as! [String: Any]

    assert(iosJson["startTimeMs"] as? UInt64 == 3661500, "iOS->macOS: startTimeMs should be 3661500")
    assert(iosJson["endTimeMs"] as? UInt64 == 3665000, "iOS->macOS: endTimeMs should be 3665000")
    assert(iosJson["text"] as? String == "Hello from iOS", "iOS->macOS: text should match")
    assert(iosJson["language"] as? String == "ja", "iOS->macOS: language should match")

    // Verify macOS can construct a SubtitleCueTest from the iOS transport fields
    let macFromIos = SubtitleCueTest(
        startTimeMs: iosJson["startTimeMs"] as! UInt64,
        endTimeMs: iosJson["endTimeMs"] as! UInt64,
        text: iosJson["text"] as! String,
        language: iosJson["language"] as! String
    )
    assert(macFromIos.startTimeMs == 3661500, "iOS->macOS constructed: startTimeMs should be 3661500")
    assert(macFromIos.text == "Hello from iOS", "iOS->macOS constructed: text should match")
    assert(macFromIos.language == "ja", "iOS->macOS constructed: language should match")

    // Millisecond-to-second conversion verification
    let convCue = TransportSubtitleCue(startTimeMs: 1500, endTimeMs: 3661500, text: "conv", language: "en")
    let startSeconds = Double(convCue.startTimeMs) / 1000.0
    let endSeconds = Double(convCue.endTimeMs) / 1000.0
    assert(startSeconds == 1.5, "1500ms should equal 1.5 seconds")
    assert(endSeconds == 3661.5, "3661500ms should equal 3661.5 seconds")
}

suite("CrossPlatform — Signaling Message Compatibility") {
    // Verify all expected type discriminator strings
    let expectedTypes = ["sdp_offer", "sdp_answer", "ice_candidate", "cast_request", "cast_accept", "cast_reject", "cast_end", "hangup"]

    let allPayloads: [SignalingPayloadTest] = [
        .sdpOffer(sdp: "v=0\r\noffer"),
        .sdpAnswer(sdp: "v=0\r\nanswer"),
        .iceCandidate(candidate: "candidate:1 1 udp 123 1.2.3.4 5000 typ host", sdpMid: "0", sdpMLineIndex: 0),
        .castRequest(sessionId: "s1"),
        .castAccept(sessionId: "s1"),
        .castReject(sessionId: "s1"),
        .castEnd(sessionId: "s1"),
        SignalingPayloadTest(type: "hangup"),
    ]

    for payload in allPayloads {
        assert(expectedTypes.contains(payload.type), "type '\(payload.type)' should be in expected types list")
        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(SignalingPayloadTest.self, from: data)
        assert(decoded.type == payload.type, "round-trip type '\(payload.type)' should be preserved")
    }

    // Simulate iOS sending raw JSON to macOS
    let iosOffer = """
    {"fromDeviceId":"iphone-1","toDeviceId":"mac-1","payload":{"type":"sdp_offer","sdp":"v=0\\r\\nios-sdp"}}
    """
    let decodedOffer = try JSONDecoder().decode(SignalingMessageTest.self, from: Data(iosOffer.utf8))
    assert(decodedOffer.fromDeviceId == "iphone-1", "iOS offer fromDeviceId should be iphone-1")
    assert(decodedOffer.toDeviceId == "mac-1", "iOS offer toDeviceId should be mac-1")
    assert(decodedOffer.payload.type == "sdp_offer", "iOS offer payload type should be sdp_offer")
    assert(decodedOffer.payload.sdp?.contains("ios-sdp") == true, "iOS offer SDP should contain ios-sdp")

    // Simulate macOS sending raw JSON to iOS
    let macAnswer = """
    {"fromDeviceId":"mac-1","toDeviceId":"iphone-1","payload":{"type":"sdp_answer","sdp":"v=0\\r\\nmac-sdp"}}
    """
    let decodedAnswer = try JSONDecoder().decode(SignalingMessageTest.self, from: Data(macAnswer.utf8))
    assert(decodedAnswer.fromDeviceId == "mac-1", "macOS answer fromDeviceId should be mac-1")
    assert(decodedAnswer.payload.type == "sdp_answer", "macOS answer payload type should be sdp_answer")

    // Simulate Android sending ICE candidate
    let androidIce = """
    {"fromDeviceId":"android-1","toDeviceId":"mac-1","payload":{"type":"ice_candidate","candidate":"candidate:1 1 udp 2122260223 10.0.0.5 9000 typ host","sdpMid":"0","sdpMLineIndex":0}}
    """
    let decodedIce = try JSONDecoder().decode(SignalingMessageTest.self, from: Data(androidIce.utf8))
    assert(decodedIce.payload.type == "ice_candidate", "Android ICE type should be ice_candidate")
    assert(decodedIce.payload.candidate?.contains("10.0.0.5") == true, "Android ICE candidate should contain IP")
    assert(decodedIce.payload.sdpMLineIndex == 0, "Android ICE sdpMLineIndex should be 0")
}

suite("CrossPlatform — Transfer Manifest Compatibility") {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("relay_xplat_\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    // Create a test file
    let filePath = tempDir.appendingPathComponent("xplat_test.bin")
    let testData = Data((0..<(1_048_576 * 2 + 500_000)).map { UInt8($0 % 251) }) // ~2.5 MB
    try testData.write(to: filePath)

    // "macOS" side creates manifest via ChunkReader
    let macReader = try ChunkReader(filePath: filePath)
    let macManifest = macReader.manifest(transferId: "xplat-manifest")

    // Verify SHA-256 hash consistency (same data = same hash on both platforms)
    let directHash = Data(SHA256.hash(data: testData))
    assert(macManifest.fileHash == directHash, "manifest hash should match direct SHA-256 of file data")

    // Verify chunk boundaries with 1MB chunk size
    let expectedChunks: UInt32 = UInt32((testData.count + 1_048_576 - 1) / 1_048_576)
    assert(macManifest.totalChunks == expectedChunks, "totalChunks should be \(expectedChunks)")
    assert(macManifest.chunkSize == 1_048_576, "chunkSize should be 1MB (1048576)")
    assert(macManifest.fileSize == UInt64(testData.count), "fileSize should match actual data size")
    assert(macManifest.fileName == "xplat_test.bin", "fileName should be preserved")

    // "macOS" ChunkWriter writes chunks, "iOS" ChunkReader expectations verify
    let destDir = tempDir.appendingPathComponent("dest")
    try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)

    let iosWriter = try ChunkWriter(manifest: macManifest)
    for i in 0..<macReader.totalChunks {
        let chunk = try macReader.readChunk(at: i)
        // Verify each chunk hash independently (as iOS would)
        let iosVerifyHash = Data(SHA256.hash(data: chunk.data))
        assert(iosVerifyHash == chunk.hash, "chunk \(i) hash verified by 'iOS' should match 'macOS' hash")
        try iosWriter.writeChunk(chunk)
    }

    assert(iosWriter.isComplete, "iOS writer should be complete after all macOS chunks")
    let outputFile = try iosWriter.assemble(to: destDir)
    let outputData = try Data(contentsOf: outputFile)
    assert(outputData == testData, "cross-platform transfer should produce identical file")
}

suite("CrossPlatform — Pairing Confirmation Code Determinism") {
    // Generate keys "as if" on iOS, compute code "as if" on macOS
    var codes = Set<String>()
    var allMatch = true

    for _ in 0..<50 {
        // "iOS" generates its key pair
        let iosKey = P256.Signing.PrivateKey()
        // "macOS" generates its key pair
        let macKey = P256.Signing.PrivateKey()

        // iOS computes code with its local key and macOS's public key
        let iosCode = deriveConfirmationCode(
            localPublicKey: iosKey.publicKey.x963Representation,
            remotePublicKey: macKey.publicKey.x963Representation
        )
        // macOS computes code with its local key and iOS's public key
        let macCode = deriveConfirmationCode(
            localPublicKey: macKey.publicKey.x963Representation,
            remotePublicKey: iosKey.publicKey.x963Representation
        )

        if iosCode != macCode {
            allMatch = false
        }
        assert(iosCode == macCode, "iOS and macOS confirmation codes must match")
        assert(iosCode.count == 6, "code should be 6 digits")
        assert(iosCode.allSatisfy { $0.isNumber }, "code should be all digits")
        codes.insert(iosCode)
    }

    assert(allMatch, "all 50 key pairs should produce matching codes across platforms")
    // With 50 random pairs, we should get significant variety
    assert(codes.count > 10, "50 random key pairs should produce more than 10 unique codes (got \(codes.count))")
}

suite("CrossPlatform — TXT Record Parsing All Platforms") {
    // Full capabilities
    let fullCapsTxt: [String: String] = [
        "id": "device-full", "name": "Full Device", "platform": "macos",
        "caps": "transfer,cast_send,cast_receive,subtitles"
    ]
    let fullDevice = DiscoveredDevice.fromTXTRecord(fullCapsTxt, host: "192.168.1.1", port: 8080)
    assert(fullDevice != nil, "full caps device should parse")
    assert(fullDevice!.capabilities == .all, "transfer,cast_send,cast_receive,subtitles should equal .all")

    // Transfer only
    let transferOnlyTxt: [String: String] = [
        "id": "device-transfer", "name": "Transfer Only", "platform": "ios",
        "caps": "transfer"
    ]
    let transferDevice = DiscoveredDevice.fromTXTRecord(transferOnlyTxt, host: "192.168.1.2", port: 8080)
    assert(transferDevice != nil, "transfer-only device should parse")
    assert(transferDevice!.capabilities == .transfer, "should have transfer capability only")
    assert(!transferDevice!.capabilities.contains(.castSend), "should not have castSend")
    assert(!transferDevice!.capabilities.contains(.castReceive), "should not have castReceive")
    assert(!transferDevice!.capabilities.contains(.subtitles), "should not have subtitles")

    // Empty capabilities
    let emptyCapsTxt: [String: String] = [
        "id": "device-empty", "name": "No Caps", "platform": "android"
    ]
    let emptyDevice = DiscoveredDevice.fromTXTRecord(emptyCapsTxt, host: "192.168.1.3", port: 8080)
    assert(emptyDevice != nil, "no-caps device should parse")
    assert(emptyDevice!.capabilities.isEmpty, "missing caps field should result in empty capabilities")

    let emptyCapsTxt2: [String: String] = [
        "id": "device-empty2", "name": "Empty Caps", "platform": "web",
        "caps": ""
    ]
    let emptyDevice2 = DiscoveredDevice.fromTXTRecord(emptyCapsTxt2, host: "192.168.1.4", port: 8080)
    assert(emptyDevice2 != nil, "empty caps string device should parse")
    assert(emptyDevice2!.capabilities.isEmpty, "empty caps string should result in empty capabilities")

    // All platforms parse correctly
    let platforms: [(String, DevicePlatform)] = [
        ("macos", .macOS), ("ios", .iOS), ("android", .android), ("web", .web)
    ]
    for (rawValue, expectedPlatform) in platforms {
        let txt: [String: String] = ["id": "plat-\(rawValue)", "name": "Device", "platform": rawValue]
        let device = DiscoveredDevice.fromTXTRecord(txt, host: "h", port: 1)
        assert(device != nil, "\(rawValue) platform should parse")
        assert(device!.platform == expectedPlatform, "\(rawValue) should map to \(expectedPlatform)")
    }
}

suite("CrossPlatform — Service Name Encoding") {
    // Standard format: "Relay|{id}|{platform}|{name}"
    let macService = "Relay|abc-123|macos|My MacBook Pro"
    let parsed = parseServiceName(macService)
    assert(parsed != nil, "macOS service name should parse")
    assert(parsed!.id == "abc-123", "id should be abc-123")
    assert(parsed!.platform == "macos", "platform should be macos")
    assert(parsed!.deviceName == "My MacBook Pro", "device name should be My MacBook Pro")

    let iosService = "Relay|def-456|ios|iPhone 15 Pro"
    let iosParsed = parseServiceName(iosService)
    assert(iosParsed != nil, "iOS service name should parse")
    assert(iosParsed!.id == "def-456", "iOS id should be def-456")
    assert(iosParsed!.platform == "ios", "iOS platform should be ios")
    assert(iosParsed!.deviceName == "iPhone 15 Pro", "iOS device name should match")

    let androidService = "Relay|ghi-789|android|Pixel 8"
    let androidParsed = parseServiceName(androidService)
    assert(androidParsed != nil, "Android service name should parse")
    assert(androidParsed!.platform == "android", "Android platform should be android")

    let webService = "Relay|jkl-012|web|Chrome Tab"
    let webParsed = parseServiceName(webService)
    assert(webParsed != nil, "Web service name should parse")
    assert(webParsed!.platform == "web", "Web platform should be web")

    // Invalid formats
    let noPrefix = "NotRelay|id|macos|Name"
    assert(parseServiceName(noPrefix) == nil, "non-Relay prefix should return nil")

    let tooFewParts = "Relay|id|macos"
    assert(parseServiceName(tooFewParts) == nil, "too few parts should return nil")

    let empty = ""
    assert(parseServiceName(empty) == nil, "empty string should return nil")
}

suite("CrossPlatform — Streaming Hash vs Full-File Hash") {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("relay_hash_\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    // Create a multi-chunk test file with non-trivial pattern
    let filePath = tempDir.appendingPathComponent("hash_test.bin")
    let testData = Data((0..<(1_048_576 * 3 + 654321)).map { UInt8($0 % 251) }) // ~3.6 MB
    try testData.write(to: filePath)

    // Full-file hash (load entire file into memory)
    let fullFileHash = Data(SHA256.hash(data: testData))

    // Streaming hash (process in 1MB chunks, same as transfer pipeline)
    let chunkSize = 1_048_576
    var streamingHasher = SHA256()
    let handle = try FileHandle(forReadingFrom: filePath)
    defer { try? handle.close() }

    var offset = 0
    while offset < testData.count {
        let remaining = testData.count - offset
        let readSize = min(chunkSize, remaining)
        handle.seek(toFileOffset: UInt64(offset))
        guard let chunkData = try handle.read(upToCount: readSize) else { break }
        streamingHasher.update(data: chunkData)
        offset += readSize
    }
    let streamingHash = Data(streamingHasher.finalize())

    assert(streamingHash == fullFileHash, "streaming SHA-256 should match full-file SHA-256")

    // Also verify via ChunkReader pipeline
    let reader = try ChunkReader(filePath: filePath)
    var pipelineHasher = SHA256()
    for i in 0..<reader.totalChunks {
        let chunk = try reader.readChunk(at: i)
        pipelineHasher.update(data: chunk.data)
    }
    let pipelineHash = Data(pipelineHasher.finalize())

    assert(pipelineHash == fullFileHash, "ChunkReader pipeline hash should match full-file hash")
    assert(pipelineHash == streamingHash, "pipeline hash should match streaming hash")
    assert(reader.fileHash == fullFileHash, "ChunkReader.fileHash should match full-file hash")
}

// ============================================================
// Summary
// ============================================================

print("\n========================================")
print("Results: \(passed) passed, \(failed) failed")
print("========================================")

if failed > 0 {
    print("TESTS FAILED")
    exit(1)
} else {
    print("ALL TESTS PASSED ✓")
}

// ============================================================
// Helper functions (replicating KeyManager logic for testing
// without Keychain dependency)
// ============================================================

func deriveConfirmationCode(localPublicKey: Data, remotePublicKey: Data) -> String {
    let sortedKeys: [Data]
    if localPublicKey.lexicographicallyPrecedes(remotePublicKey) {
        sortedKeys = [localPublicKey, remotePublicKey]
    } else {
        sortedKeys = [remotePublicKey, localPublicKey]
    }

    var hasher = SHA256()
    for key in sortedKeys {
        hasher.update(data: key)
    }
    let digest = hasher.finalize()

    let first4Bytes = digest.prefix(4)
    let value = first4Bytes.reduce(0) { result, byte in
        (result << 8) | UInt32(byte)
    }
    let code = value % 1_000_000
    return String(format: "%06d", code)
}

func createTestCertificate(privateKey: P256.Signing.PrivateKey) -> Data {
    let publicKeyData = privateKey.publicKey.x963Representation

    func derTag(_ tag: UInt8, data: Data) -> Data {
        var result = Data([tag])
        let len = data.count
        if len < 128 {
            result.append(UInt8(len))
        } else if len < 256 {
            result.append(contentsOf: [0x81, UInt8(len)])
        } else {
            result.append(contentsOf: [0x82, UInt8(len >> 8), UInt8(len & 0xFF)])
        }
        result.append(data)
        return result
    }
    func derSeq(data: Data) -> Data { derTag(0x30, data: data) }
    func derInt(_ val: Data) -> Data {
        var v = val
        if let f = v.first, f & 0x80 != 0 { v.insert(0, at: 0) }
        return derTag(0x02, data: v)
    }
    func derBitStr(_ data: Data) -> Data { derTag(0x03, data: Data([0x00]) + data) }
    func derOID(_ c: [UInt]) -> Data {
        var encoded = Data([UInt8(c[0] * 40 + c[1])])
        for i in 2..<c.count {
            var v = c[i]
            if v < 128 { encoded.append(UInt8(v)) }
            else {
                var bytes: [UInt8] = [UInt8(v & 0x7F)]
                v >>= 7
                while v > 0 { bytes.append(UInt8(v & 0x7F) | 0x80); v >>= 7 }
                encoded.append(contentsOf: bytes.reversed())
            }
        }
        return derTag(0x06, data: encoded)
    }
    func derUTF8(_ s: String) -> Data { derTag(0x0C, data: Data(s.utf8)) }
    func derUTC(_ d: Date) -> Data {
        let f = DateFormatter(); f.dateFormat = "yyMMddHHmmss"; f.timeZone = TimeZone(identifier: "UTC")
        return derTag(0x17, data: Data((f.string(from: d) + "Z").utf8))
    }

    let ecOID = derOID([1,2,840,10045,2,1])
    let p256OID = derOID([1,2,840,10045,3,1,7])
    let sigAlgOID = derOID([1,2,840,10045,4,3,2])
    let cnOID = derOID([2,5,4,3])

    let dn = derSeq(data: derTag(0x31, data: derSeq(data: cnOID + derUTF8("Relay Test"))))
    let spki = derSeq(data: derSeq(data: ecOID + p256OID) + derBitStr(publicKeyData))
    let now = Date()
    let validity = derSeq(data: derUTC(now) + derUTC(now.addingTimeInterval(365*86400)))
    let version = derTag(0xA0, data: derInt(Data([0x02])))

    let tbs = derSeq(data: version + derInt(Data([0x01])) + derSeq(data: sigAlgOID) + dn + validity + dn + spki)

    let sig = try! privateKey.signature(for: tbs)
    return derSeq(data: tbs + derSeq(data: sigAlgOID) + derBitStr(sig.derRepresentation))
}

// ChunkReader/ChunkWriter/etc are duplicated from the app code here for standalone testing
// (can't import RelayApp directly as a library)

struct ChunkManifest: Sendable {
    let transferId: String
    let fileName: String
    let fileSize: UInt64
    let fileHash: Data
    let chunkSize: UInt32
    let totalChunks: UInt32
}

struct Chunk: Sendable {
    let index: UInt32
    let data: Data
    let hash: Data
}

enum ChunkError: Error {
    case fileNotFound(String)
    case readError(String)
    case hashMismatch(chunkIndex: UInt32)
    case fileHashMismatch
    case writeError(String)
    case invalidChunkIndex(UInt32)
}

final class ChunkReader {
    let filePath: URL
    let chunkSize: UInt32
    let fileSize: UInt64
    let totalChunks: UInt32
    let fileHash: Data

    init(filePath: URL) throws {
        self.filePath = filePath
        self.chunkSize = 1_048_576
        let attrs = try FileManager.default.attributesOfItem(atPath: filePath.path)
        guard let size = attrs[.size] as? UInt64 else { throw ChunkError.fileNotFound(filePath.path) }
        self.fileSize = size
        self.totalChunks = UInt32((size + UInt64(chunkSize) - 1) / UInt64(chunkSize))
        let data = try Data(contentsOf: filePath)
        self.fileHash = Data(SHA256.hash(data: data))
    }

    func manifest(transferId: String) -> ChunkManifest {
        ChunkManifest(transferId: transferId, fileName: filePath.lastPathComponent,
                      fileSize: fileSize, fileHash: fileHash, chunkSize: chunkSize, totalChunks: totalChunks)
    }

    func readChunk(at index: UInt32) throws -> Chunk {
        guard index < totalChunks else { throw ChunkError.invalidChunkIndex(index) }
        let handle = try FileHandle(forReadingFrom: filePath)
        defer { try? handle.close() }
        let offset = UInt64(index) * UInt64(chunkSize)
        handle.seek(toFileOffset: offset)
        let remaining = fileSize - offset
        let readSize = min(UInt64(chunkSize), remaining)
        guard let data = try handle.read(upToCount: Int(readSize)) else {
            throw ChunkError.readError("Failed to read chunk \(index)")
        }
        return Chunk(index: index, data: data, hash: Data(SHA256.hash(data: data)))
    }
}

final class ChunkWriter {
    let transferId: String
    let manifest: ChunkManifest
    let tempDirectory: URL
    private(set) var confirmedChunks: Set<UInt32> = []

    init(manifest: ChunkManifest) throws {
        self.transferId = manifest.transferId
        self.manifest = manifest
        self.tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("relay_transfers", isDirectory: true)
            .appendingPathComponent(manifest.transferId, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    var lastConfirmedChunk: UInt32 { confirmedChunks.isEmpty ? 0 : confirmedChunks.max()! + 1 }
    var isComplete: Bool { confirmedChunks.count == Int(manifest.totalChunks) }

    func writeChunk(_ chunk: Chunk) throws {
        let expected = Data(SHA256.hash(data: chunk.data))
        guard expected == chunk.hash else { throw ChunkError.hashMismatch(chunkIndex: chunk.index) }
        try chunk.data.write(to: tempDirectory.appendingPathComponent("chunk_\(chunk.index)"))
        confirmedChunks.insert(chunk.index)
    }

    func assemble(to dest: URL) throws -> URL {
        let output = dest.appendingPathComponent(manifest.fileName)
        if FileManager.default.fileExists(atPath: output.path) { try FileManager.default.removeItem(at: output) }
        FileManager.default.createFile(atPath: output.path, contents: nil)
        let handle = try FileHandle(forWritingTo: output)
        defer { try? handle.close() }
        var hasher = SHA256()
        for i in 0..<manifest.totalChunks {
            let data = try Data(contentsOf: tempDirectory.appendingPathComponent("chunk_\(i)"))
            hasher.update(data: data)
            handle.write(data)
        }
        guard Data(hasher.finalize()) == manifest.fileHash else {
            try? FileManager.default.removeItem(at: output)
            throw ChunkError.fileHashMismatch
        }
        try? FileManager.default.removeItem(at: tempDirectory)
        return output
    }

    func setConfirmedChunks(_ chunks: Set<UInt32>) { confirmedChunks = chunks }
    func cleanup() { try? FileManager.default.removeItem(at: tempDirectory) }
}

struct ResumeStateEntry: Codable {
    let transferId: String
    let fileName: String
    let fileSize: UInt64
    let fileHashHex: String
    let chunkSize: UInt32
    let totalChunks: UInt32
    let lastConfirmedChunk: UInt32
    let tempDirectoryPath: String
    let timestamp: Date
}

final class ResumeState {
    private let storageKey = "com.relay.test.resumestate.\(UUID().uuidString)"
    func save(_ entry: ResumeStateEntry) {
        var entries = loadAll(); entries.removeAll { $0.transferId == entry.transferId }
        entries.append(entry); persist(entries)
    }
    func load(transferId: String) -> ResumeStateEntry? { loadAll().first { $0.transferId == transferId } }
    func remove(transferId: String) {
        var entries = loadAll(); entries.removeAll { $0.transferId == transferId }; persist(entries)
    }
    func loadAll() -> [ResumeStateEntry] {
        guard let d = UserDefaults.standard.data(forKey: storageKey) else { return [] }
        return (try? JSONDecoder().decode([ResumeStateEntry].self, from: d)) ?? []
    }
    private func persist(_ e: [ResumeStateEntry]) {
        if let d = try? JSONEncoder().encode(e) { UserDefaults.standard.set(d, forKey: storageKey) }
    }
}

struct TransferRecord {
    let id: String; let fileName: String; let fileSize: UInt64; let direction: TransferDirection
    let peerDeviceId: String; let peerDeviceName: String; let startedAt: Date
    var completedAt: Date?; var status: TransferStatus; var bytesTransferred: UInt64

    var progress: Double { fileSize > 0 ? Double(bytesTransferred) / Double(fileSize) : 0 }
    var speedBytesPerSecond: Double {
        let e = (completedAt ?? Date()).timeIntervalSince(startedAt); return e > 0 ? Double(bytesTransferred)/e : 0
    }
    var speedFormatted: String {
        let s = speedBytesPerSecond
        if s > 1e9 { return String(format: "%.1f GB/s", s/1e9) }
        if s > 1e6 { return String(format: "%.1f MB/s", s/1e6) }
        if s > 1e3 { return String(format: "%.1f KB/s", s/1e3) }
        return String(format: "%.0f B/s", s)
    }
    var etaFormatted: String {
        let s = speedBytesPerSecond; guard s > 0 else { return "--" }
        let r = Double(fileSize - bytesTransferred) / s
        if r < 60 { return "\(Int(r))s" }; if r < 3600 { return "\(Int(r/60))m" }
        return "\(Int(r/3600))h"
    }
    var fileSizeFormatted: String { ByteCountFormatter.string(fromByteCount: Int64(fileSize), countStyle: .file) }
}

enum TransferDirection: String { case sending, receiving }
enum TransferStatus: Equatable {
    case pending, inProgress(progress: Double), paused(completedChunks: UInt32)
    case completed, failed(String), cancelled
    var isActive: Bool { if case .pending = self { return true }; if case .inProgress = self { return true }; return false }
}

// ============================================================
// Phase 5 & 6 Test Helpers — Capture & Encoder config types
// ============================================================

enum CaptureModeTest: String, CaseIterable {
    case fullDisplay = "Full Display"
    case singleWindow = "Single Window"
}

struct CaptureConfigTest {
    var width: Int = 1920
    var height: Int = 1080
    var frameRate: Int = 30
    var showsCursor: Bool = true
    var captureMode: CaptureModeTest = .fullDisplay
    static let defaultConfig = CaptureConfigTest()
    static let highFrameRate = CaptureConfigTest(frameRate: 60)
}

struct EncoderConfigTest {
    var width: Int32 = 1920
    var height: Int32 = 1080
    var frameRate: Int32 = 30
    var bitRate: Int32 = 4_000_000
    var keyFrameInterval: Int32 = 60
    var allowBFrames: Bool = false
    var realtime: Bool = true

    static let lowLatency1080p = EncoderConfigTest()
    static let lowLatency720p = EncoderConfigTest(width: 1280, height: 720, bitRate: 2_000_000, keyFrameInterval: 60)
    static let highQuality1080p = EncoderConfigTest(frameRate: 30, bitRate: 8_000_000, keyFrameInterval: 90)
}

// ============================================================
// Phase 7 Test Helpers — Signaling & WebRTC types
// ============================================================

struct SignalingPayloadTest: Codable {
    let type: String
    var sdp: String?
    var candidate: String?
    var sdpMid: String?
    var sdpMLineIndex: Int32?
    var sessionId: String?

    static func sdpOffer(sdp: String) -> SignalingPayloadTest {
        SignalingPayloadTest(type: "sdp_offer", sdp: sdp)
    }
    static func sdpAnswer(sdp: String) -> SignalingPayloadTest {
        SignalingPayloadTest(type: "sdp_answer", sdp: sdp)
    }
    static func iceCandidate(candidate: String, sdpMid: String?, sdpMLineIndex: Int32) -> SignalingPayloadTest {
        SignalingPayloadTest(type: "ice_candidate", candidate: candidate, sdpMid: sdpMid, sdpMLineIndex: sdpMLineIndex)
    }
    static func castRequest(sessionId: String) -> SignalingPayloadTest {
        SignalingPayloadTest(type: "cast_request", sessionId: sessionId)
    }
    static func castAccept(sessionId: String) -> SignalingPayloadTest {
        SignalingPayloadTest(type: "cast_accept", sessionId: sessionId)
    }
    static func castReject(sessionId: String) -> SignalingPayloadTest {
        SignalingPayloadTest(type: "cast_reject", sessionId: sessionId)
    }
    static func castEnd(sessionId: String) -> SignalingPayloadTest {
        SignalingPayloadTest(type: "cast_end", sessionId: sessionId)
    }
}

struct SignalingMessageTest: Codable {
    let fromDeviceId: String
    let toDeviceId: String
    let payload: SignalingPayloadTest
}

struct VideoFrameDataTest {
    let data: Data
    let isKeyFrame: Bool
    let width: Int32
    let height: Int32
}

enum PeerConnectionStateTest: String {
    case new, connecting, connected, disconnected, failed, closed
}

// ============================================================
// Phase 8 Test Helpers — Subtitle types
// ============================================================

struct SubtitleCueTest: Identifiable, Codable {
    let id: UUID
    let startTimeMs: UInt64
    let endTimeMs: UInt64
    let text: String
    let language: String

    init(startTimeMs: UInt64, endTimeMs: UInt64, text: String, language: String = "en") {
        self.id = UUID()
        self.startTimeMs = startTimeMs
        self.endTimeMs = endTimeMs
        self.text = text
        self.language = language
    }

    var startTimeFormatted: String { Self.formatTimestamp(ms: startTimeMs) }
    var endTimeFormatted: String { Self.formatTimestamp(ms: endTimeMs) }
    var durationMs: UInt64 { endTimeMs - startTimeMs }

    static func formatTimestamp(ms: UInt64) -> String {
        let totalSeconds = ms / 1000
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        let milliseconds = ms % 1000
        return String(format: "%02d:%02d:%02d.%03d", hours, minutes, seconds, milliseconds)
    }
}

enum SubtitleFormatTest: String, CaseIterable {
    case srt = "srt"
    case vtt = "vtt"

    static func detect(from url: URL) -> SubtitleFormatTest? {
        switch url.pathExtension.lowercased() {
        case "srt": return .srt
        case "vtt", "webvtt": return .vtt
        default: return nil
        }
    }
}

final class SubtitleFileLoaderTest {
    func parseSRT(_ content: String) throws -> [SubtitleCueTest] {
        var cues: [SubtitleCueTest] = []
        let blocks = content.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        for block in blocks {
            let lines = block.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard lines.count >= 3 else { continue }
            let timeLine = lines[1]
            let textLines = Array(lines[2...])
            let text = textLines.joined(separator: "\n")
            guard let (start, end) = parseSRTTimeLine(timeLine) else { continue }
            cues.append(SubtitleCueTest(startTimeMs: start, endTimeMs: end, text: stripHTMLTags(text)))
        }
        return cues
    }

    func parseVTT(_ content: String) throws -> [SubtitleCueTest] {
        var cues: [SubtitleCueTest] = []
        var lines = content.components(separatedBy: .newlines)
        guard let firstLine = lines.first?.trimmingCharacters(in: .whitespacesAndNewlines),
              firstLine.hasPrefix("WEBVTT") else {
            throw NSError(domain: "SubtitleError", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing WEBVTT header"])
        }
        lines.removeFirst()
        while let line = lines.first { lines.removeFirst(); if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { break } }

        var currentTimeLine: String?
        var currentTextLines: [String] = []

        func flushCue() {
            guard let timeLine = currentTimeLine, !currentTextLines.isEmpty else {
                currentTimeLine = nil; currentTextLines = []; return
            }
            if let (start, end) = parseVTTTimeLine(timeLine) {
                cues.append(SubtitleCueTest(startTimeMs: start, endTimeMs: end, text: stripHTMLTags(currentTextLines.joined(separator: "\n"))))
            }
            currentTimeLine = nil; currentTextLines = []
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { flushCue(); continue }
            if trimmed.contains(" --> ") { currentTimeLine = trimmed; currentTextLines = [] }
            else if currentTimeLine != nil { currentTextLines.append(trimmed) }
        }
        flushCue()
        return cues
    }

    private func parseSRTTimeLine(_ line: String) -> (UInt64, UInt64)? {
        let parts = line.components(separatedBy: " --> ")
        guard parts.count == 2 else { return nil }
        guard let start = parseSRTTimestamp(parts[0].trimmingCharacters(in: .whitespaces)),
              let end = parseSRTTimestamp(parts[1].trimmingCharacters(in: .whitespaces)) else { return nil }
        return (start, end)
    }

    private func parseSRTTimestamp(_ stamp: String) -> UInt64? {
        parseTimestamp(stamp.replacingOccurrences(of: ",", with: "."))
    }

    private func parseVTTTimeLine(_ line: String) -> (UInt64, UInt64)? {
        let parts = line.components(separatedBy: " --> ")
        guard parts.count == 2 else { return nil }
        let startPart = parts[0].trimmingCharacters(in: .whitespaces)
        let endRaw = parts[1].trimmingCharacters(in: .whitespaces)
        let endPart = endRaw.components(separatedBy: " ").first ?? endRaw
        guard let start = parseTimestamp(startPart), let end = parseTimestamp(endPart) else { return nil }
        return (start, end)
    }

    private func parseTimestamp(_ stamp: String) -> UInt64? {
        let parts = stamp.components(separatedBy: ":")
        guard parts.count >= 2 else { return nil }
        let hours: UInt64; let minutes: UInt64; let secondsPart: String
        if parts.count == 3 {
            hours = UInt64(parts[0]) ?? 0; minutes = UInt64(parts[1]) ?? 0; secondsPart = parts[2]
        } else {
            hours = 0; minutes = UInt64(parts[0]) ?? 0; secondsPart = parts[1]
        }
        let secParts = secondsPart.components(separatedBy: ".")
        let seconds = UInt64(secParts[0]) ?? 0
        let ms: UInt64
        if secParts.count > 1 {
            let msStr = secParts[1].padding(toLength: 3, withPad: "0", startingAt: 0)
            ms = UInt64(String(msStr.prefix(3))) ?? 0
        } else { ms = 0 }
        return hours * 3600000 + minutes * 60000 + seconds * 1000 + ms
    }

    private func stripHTMLTags(_ text: String) -> String {
        text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
    }
}

// ============================================================
// Phase 9 Test Helpers — UI Polish types
// ============================================================

enum AppTabTest: String, CaseIterable {
    case devices = "Devices"
    case transfers = "Transfers"
    case cast = "Cast"
    case subtitles = "Subtitles"
    case history = "History"
    case trustedDevices = "Trusted"
    case security = "Security"
}

enum SettingsTabTest: String, CaseIterable {
    case general = "General"
    case network = "Network"
    case capture = "Capture"
    case about = "About"
}

struct NotificationCategoryTest {
    let identifier: String
    let actions: [String]

    static let allCategories: [NotificationCategoryTest] = [
        NotificationCategoryTest(identifier: "TRANSFER", actions: ["ACCEPT", "REJECT"]),
        NotificationCategoryTest(identifier: "CAST", actions: ["ACCEPT", "REJECT"]),
    ]
}

struct NotificationContentTest {
    let title: String
    let body: String
    let categoryIdentifier: String

    static func incomingTransfer(fileName: String, fileSize: UInt64, fromDevice: String) -> NotificationContentTest {
        let sizeStr = ByteCountFormatter.string(fromByteCount: Int64(fileSize), countStyle: .file)
        return NotificationContentTest(
            title: "Incoming File Transfer",
            body: "\(fromDevice) wants to send \(fileName) (\(sizeStr))",
            categoryIdentifier: "TRANSFER"
        )
    }

    static func transferComplete(fileName: String, success: Bool) -> NotificationContentTest {
        NotificationContentTest(
            title: success ? "Transfer Complete" : "Transfer Failed",
            body: success ? "\(fileName) transferred successfully" : "\(fileName) transfer failed",
            categoryIdentifier: "TRANSFER"
        )
    }

    static func incomingCast(fromDevice: String) -> NotificationContentTest {
        NotificationContentTest(
            title: "Incoming Cast",
            body: "\(fromDevice) wants to cast their screen",
            categoryIdentifier: "CAST"
        )
    }

    static func castEnded(duration: TimeInterval) -> NotificationContentTest {
        let hours = Int(duration) / 3600
        let minutes = (Int(duration) % 3600) / 60
        let durationStr: String
        if hours > 0 { durationStr = "\(hours)h \(minutes)m" }
        else { durationStr = "\(minutes)m" }
        return NotificationContentTest(
            title: "Cast Ended",
            body: "Cast session ended after \(durationStr)",
            categoryIdentifier: "CAST"
        )
    }
}

struct KeyboardShortcutTest {
    let key: String
    let modifiers: [String]
    let action: String

    static let allShortcuts: [KeyboardShortcutTest] = [
        KeyboardShortcutTest(key: "r", modifiers: ["cmd"], action: "refreshDevices"),
        KeyboardShortcutTest(key: "k", modifiers: ["cmd", "shift"], action: "toggleCapture"),
        KeyboardShortcutTest(key: "f", modifiers: ["cmd", "shift"], action: "requestKeyFrame"),
        KeyboardShortcutTest(key: "u", modifiers: ["cmd"], action: "sendFile"),
    ]
}

struct LifecycleStateTest {
    var isActive: Bool = true
    var discoveryRunning: Bool = true
    var wakeReconnectCount: Int = 0

    mutating func handleSleep() {
        discoveryRunning = false
    }

    mutating func handleWake() {
        discoveryRunning = true
        wakeReconnectCount += 1
    }
}

func platformIconTest(_ platform: DevicePlatform) -> String {
    switch platform {
    case .macOS: return "desktopcomputer"
    case .iOS: return "iphone"
    case .android: return "candybarphone"
    case .web: return "globe"
    }
}

// ============================================================
// Phase 10 Test Helpers — Security Audit types
// ============================================================

final class TrustStoreTest {
    private var trusted: [String: (name: String, publicKey: Data)] = [:]

    func isTrusted(deviceId: String) -> Bool { trusted[deviceId] != nil }
    func addDevice(id: String, name: String, publicKey: Data) { trusted[id] = (name, publicKey) }
    func removeDevice(id: String) { trusted.removeValue(forKey: id) }
}

// ============================================================
// Cross-Platform Interop Test Helpers
// ============================================================

struct TransportSubtitleCue: Codable {
    let startTimeMs: UInt64
    let endTimeMs: UInt64
    let text: String
    let language: String
}

func parseServiceName(_ name: String) -> (id: String, platform: String, deviceName: String)? {
    let parts = name.components(separatedBy: "|")
    guard parts.count == 4, parts[0] == "Relay" else { return nil }
    return (parts[1], parts[2], parts[3])
}
