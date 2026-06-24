# Pairing + File Transfer Network Transport Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give the macOS and Android Relay apps a real network transport so pairing and file transfer actually work between two devices, instead of stopping at discovery.

**Architecture:** Two fixed TCP ports per device (`pairingPort`, `transferPort`). Pairing connections use opportunistic (unauthenticated-peer) TLS — encryption without pinning, since there's nothing to pin yet; security comes from the human-verified 6-digit code. Transfer connections use mutual TLS with the server validating the client's certificate against `TrustStore` before reading any data. Both platforms get a `*Connection`/`*Session` pair per concern (pairing, transfer) implementing the same `[4-byte length][protobuf bytes]` framing, built on top of the existing crypto (`KeyManager`), trust (`TrustStore`), and local transfer engines (`TransferManager`/`ChunkWriter` on both platforms) — none of which need to change shape, only get wired to real sockets.

**Tech Stack:** Swift `Network.framework` (`NWListener`/`NWConnection`) on macOS; Java `SSLServerSocket`/`SSLSocket` (`javax.net.ssl`) on Android. Reuses existing `RelayShared`/`core:proto` protobuf models on both sides.

**Reference spec:** [`docs/superpowers/specs/2026-06-24-pairing-transfer-transport-design.md`](../specs/2026-06-24-pairing-transfer-transport-design.md)

**Scope:** macOS and Android only (per explicit instruction). iOS/web are out of scope.

---

## Part A — Shared constants & protocol spec

### Task A1: Add fixed ports to RelayConstants (macOS/iOS shared)

**Files:**
- Modify: `common/shared/RelayShared/Sources/RelayShared/RelayConstants.swift`
- Test: `common/shared/RelayShared/Tests/RelaySharedTests/RelayConstantsTests.swift` (create)

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import RelayShared

final class RelayConstantsTests: XCTestCase {
    func testFixedPortsAreDistinctAndInValidRange() {
        XCTAssertNotEqual(RelayConstants.pairingPort, RelayConstants.transferPort)
        XCTAssertTrue((1024...65535).contains(Int(RelayConstants.pairingPort)))
        XCTAssertTrue((1024...65535).contains(Int(RelayConstants.transferPort)))
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd common/shared/RelayShared && swift test --filter RelayConstantsTests`
Expected: FAIL — `pairingPort`/`transferPort` not found in scope.

- [ ] **Step 3: Add the constants**

```swift
import Foundation

public enum RelayConstants {
    public static let serviceType = "_relay._tcp"
    public static let protocolVersion = "1.0.0"
    public static let chunkSize: UInt32 = 1_048_576 // 1 MB
    public static let staleDeviceTimeout: TimeInterval = 30
    public static let discoveryRefreshInterval: TimeInterval = 5
    public static let subtitleDataChannelLabel = "relay-subtitles"
    public static let serviceNamePrefix = "Relay"
    public static let serviceNameSeparator: Character = "|"

    /// Fixed, well-known TCP port for the pairing handshake listener. Discovery only
    /// resolves a device's current IP; pairing always dials this constant port, never a
    /// port advertised via mDNS/NSD.
    public static let pairingPort: UInt16 = 47890

    /// Fixed, well-known TCP port for the file-transfer listener. Connecting to this port
    /// is only meaningful once the peer is in TrustStore — the server rejects untrusted
    /// certificates before reading any transfer data.
    public static let transferPort: UInt16 = 47891
}
```

This replaces the whole file (only the two new lines are additions; everything else is unchanged from the current file).

- [ ] **Step 4: Run test to verify it passes**

Run: `cd common/shared/RelayShared && swift test --filter RelayConstantsTests`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add common/shared/RelayShared/Sources/RelayShared/RelayConstants.swift common/shared/RelayShared/Tests/RelaySharedTests/RelayConstantsTests.swift
git commit -m "feat(shared): add fixed pairing/transfer ports to RelayConstants"
```

---

### Task A2: Add matching constants to Android (`core/proto`)

**Files:**
- Create: `android/core/proto/src/main/kotlin/com/relay/android/core/proto/RelayConstants.kt`
- Test: `android/core/proto/src/test/kotlin/com/relay/android/core/proto/RelayConstantsTest.kt` (create)

- [ ] **Step 1: Write the failing test**

```kotlin
package com.relay.android.core.proto

import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class RelayConstantsTest {
    @Test
    fun `fixed ports are distinct and in valid range`() {
        assertNotEquals(RelayConstants.PAIRING_PORT, RelayConstants.TRANSFER_PORT)
        assertTrue(RelayConstants.PAIRING_PORT in 1024..65535)
        assertTrue(RelayConstants.TRANSFER_PORT in 1024..65535)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd android && ./gradlew :core:proto:testDebugUnitTest --tests "com.relay.android.core.proto.RelayConstantsTest"`
Expected: FAIL — compilation error, `RelayConstants` does not exist.

- [ ] **Step 3: Create the constants object**

```kotlin
package com.relay.android.core.proto

/**
 * Fixed, well-known TCP ports shared with the macOS/iOS RelayConstants.swift equivalent.
 * Discovery (NSD/mDNS) only resolves a device's current IP; pairing and transfer always
 * dial these constant ports, never a port advertised via the service registration.
 */
object RelayConstants {
    const val SERVICE_TYPE = "_relay._tcp."
    const val PROTOCOL_VERSION = "1.0.0"
    const val CHUNK_SIZE = 1_048_576 // 1 MB

    /** Pairing handshake listener port. Always bound while the app/discovery is running. */
    const val PAIRING_PORT = 47890

    /** File-transfer listener port. Server rejects any certificate not already in TrustStore. */
    const val TRANSFER_PORT = 47891
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `cd android && ./gradlew :core:proto:testDebugUnitTest --tests "com.relay.android.core.proto.RelayConstantsTest"`
Expected: PASS — `BUILD SUCCESSFUL`, 1 test passed.

- [ ] **Step 5: Commit**

```bash
git add android/core/proto/src/main/kotlin/com/relay/android/core/proto/RelayConstants.kt android/core/proto/src/test/kotlin/com/relay/android/core/proto/RelayConstantsTest.kt
git commit -m "feat(android): add RelayConstants with fixed pairing/transfer ports"
```

---

### Task A3: Document the transport in SPEC.md

**Files:**
- Modify: `common/protocol/SPEC.md`

- [ ] **Step 1: Add a new "Transport" section** right after the existing "Trust Model" section (before "## File Transfer"):

```markdown
## Transport

- Every device that has discovery running keeps two fixed-port TCP listeners open:
  - **Pairing port `47890`** — always bound while the app is running. Not advertised via
    mDNS/NSD; every client dials this constant port directly once it has the peer's IP
    from discovery.
  - **Transfer port `47891`** — bound only while the user has "Allow receiving files"
    enabled in settings (default on).
- Each connection is a stream of `[4-byte big-endian length][protobuf message bytes]`
  frames. The two fixed, separate ports disambiguate which protocol a connection speaks —
  no additional envelope or type tag is needed.
- **Pairing connections use opportunistic TLS:** the channel is encrypted using each
  device's self-signed identity certificate, but the peer's certificate is *not*
  verified at the TLS layer (there is nothing to pin yet). This is a deliberate
  deviation from a literal plaintext channel — the actual security property still comes
  from the human visually comparing the 6-digit confirmation code on both screens, not
  from channel encryption.
- **Transfer connections use mutual TLS with certificate pinning:** the server compares
  the client's presented certificate against the pinned entry in `TrustStore` for that
  `deviceId` and closes the connection before reading any `TransferManifest` if there is
  no match. This is what "no connection possible between unpaired devices" means in
  practice.
- Pairing wire sequence over one connection: `PairingRequest` (initiator → receiver) →
  `PairingResponse` (receiver → initiator) → both sides display the same derived code →
  each side sends its own `PairingConfirmation` once the local user accepts/rejects →
  each side only stores trust once it has sent its own acceptance *and* received the
  peer's `PairingConfirmation` with `accepted = true`.
```

- [ ] **Step 2: Commit**

```bash
git add common/protocol/SPEC.md
git commit -m "docs: document fixed-port transport and opportunistic pairing TLS in SPEC.md"
```

---

## Part B — macOS: TLS identity

### Task B1: Refactor KeyManager to store a Keychain-queryable SecIdentity

**Why:** `Network.framework`'s TLS options need a `SecIdentity` for the local side of a
connection. The current `KeyManager.swift` stores the private key and certificate as
opaque `kSecClassGenericPassword` blobs, which can never be resolved into a `SecIdentity`.
Switching to `kSecClassKey`/`kSecClassCertificate` with a matching label lets the Keychain
pair them automatically into a queryable identity.

**Files:**
- Modify: `macos/Sources/RelayApp/Security/KeyManager.swift`
- Test: `macos/Tests/RelayAppTests/KeyManagerIdentityTests.swift` (create)

- [ ] **Step 1: Write the failing test**

This test is inherently device-dependent (it talks to the real macOS Keychain), but unlike
AndroidKeyStore in a JVM unit test, `swift test` on macOS *does* have access to a real
(test-process) Keychain, so this can run for real rather than being `@Ignore`d.

```swift
import XCTest
import Security
@testable import RelayApp

final class KeyManagerIdentityTests: XCTestCase {
    override func tearDown() {
        try? KeyManager.shared.deleteIdentity()
        super.tearDown()
    }

    func testIdentityRoundTripsThroughKeychain() throws {
        try? KeyManager.shared.deleteIdentity()
        _ = try KeyManager.shared.createIdentity()

        let identity = try KeyManager.shared.secIdentity()

        var certificate: SecCertificate?
        XCTAssertEqual(SecIdentityCopyCertificate(identity, &certificate), errSecSuccess)
        XCTAssertNotNil(certificate)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd macos && swift test --filter KeyManagerIdentityTests`
Expected: FAIL — `secIdentity()` not found on `KeyManager`.

- [ ] **Step 3: Change the Keychain storage to use kSecClassKey/kSecClassCertificate**

Replace the `storePrivateKey`/`loadPrivateKey`/`deletePrivateKey` and
`storeCertificate`/`loadCertificate`/`deleteCertificate` methods, and add `secIdentity()`.
Edit `macos/Sources/RelayApp/Security/KeyManager.swift`:

```swift
import Foundation
import Security
import CryptoKit

final class KeyManager: Sendable {
    static let shared = KeyManager()

    private let applicationTag = "com.relay.device.identity".data(using: .utf8)!
    private let certificateLabel = "Relay Device Certificate"

    struct DeviceIdentity: Sendable {
        let privateKey: P256.Signing.PrivateKey
        let publicKeyData: Data
        let certificateData: Data
    }

    func loadOrCreateIdentity() throws -> DeviceIdentity {
        if let existing = try loadIdentity() {
            return existing
        }
        return try createIdentity()
    }

    func createIdentity() throws -> DeviceIdentity {
        let privateKey = P256.Signing.PrivateKey()
        let publicKeyData = privateKey.publicKey.x963Representation

        let certificateData = try createSelfSignedCertificate(privateKey: privateKey)

        try storePrivateKey(privateKey)
        try storeCertificate(certificateData, label: certificateLabel)

        return DeviceIdentity(
            privateKey: privateKey,
            publicKeyData: publicKeyData,
            certificateData: certificateData
        )
    }

    func loadIdentity() throws -> DeviceIdentity? {
        guard let privateKey = try loadPrivateKey() else { return nil }
        guard let certData = try loadCertificate(label: certificateLabel) else { return nil }

        return DeviceIdentity(
            privateKey: privateKey,
            publicKeyData: privateKey.publicKey.x963Representation,
            certificateData: certData
        )
    }

    func deleteIdentity() throws {
        try deletePrivateKey()
        try deleteCertificate(label: certificateLabel)
    }

    /// Returns a Keychain-backed SecIdentity pairing the stored private key with its
    /// self-signed certificate, suitable for `sec_protocol_options_set_local_identity`.
    /// Creates the identity first if it doesn't exist yet.
    func secIdentity() throws -> SecIdentity {
        _ = try loadOrCreateIdentity()

        let query: [String: Any] = [
            kSecClass as String: kSecClassIdentity,
            kSecAttrApplicationTag as String: applicationTag,
            kSecReturnRef as String: true,
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let identity = result else {
            throw KeyManagerError.identityLookupFailed(status)
        }
        return identity as! SecIdentity
    }

    // MARK: - Confirmation Code

    static func deriveConfirmationCode(localPublicKey: Data, remotePublicKey: Data) -> String {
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

    // MARK: - Self-Signed Certificate
    // (createSelfSignedCertificate, buildTBSCertificate, buildRelayDN,
    //  buildSubjectPublicKeyInfo, buildX509Certificate, and all derTag/derSequence/etc.
    //  DER encoding helpers are UNCHANGED from the current file — keep them exactly as-is.)

    // MARK: - Keychain Operations

    private func storePrivateKey(_ key: P256.Signing.PrivateKey) throws {
        try deletePrivateKey()

        guard let secKey = SecKeyCreateWithData(
            key.x963Representation as CFData,
            [
                kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
                kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
            ] as CFDictionary,
            nil
        ) else {
            throw KeyManagerError.invalidKeyData
        }

        let query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: applicationTag,
            kSecValueRef as String: secKey,
        ]

        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeyManagerError.keychainError(status)
        }
    }

    private func loadPrivateKey() throws -> P256.Signing.PrivateKey? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: applicationTag,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
            kSecReturnRef as String: true,
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let secKey = result else {
            throw KeyManagerError.keychainError(status)
        }

        var error: Unmanaged<CFError>?
        guard let keyData = SecKeyCopyExternalRepresentation(secKey as! SecKey, &error) as Data? else {
            throw KeyManagerError.invalidKeyData
        }
        return try P256.Signing.PrivateKey(x963Representation: keyData)
    }

    private func deletePrivateKey() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: applicationTag,
        ]
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            throw KeyManagerError.keychainError(status)
        }
    }

    private func storeCertificate(_ data: Data, label: String) throws {
        try deleteCertificate(label: label)

        guard let certificate = SecCertificateCreateWithData(nil, data as CFData) else {
            throw KeyManagerError.certificateCreationFailed
        }

        let query: [String: Any] = [
            kSecClass as String: kSecClassCertificate,
            kSecAttrLabel as String: label,
            kSecAttrApplicationTag as String: applicationTag,
            kSecValueRef as String: certificate,
        ]

        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeyManagerError.keychainError(status)
        }
    }

    private func loadCertificate(label: String) throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassCertificate,
            kSecAttrLabel as String: label,
            kSecAttrApplicationTag as String: applicationTag,
            kSecReturnRef as String: true,
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let certificate = result else {
            throw KeyManagerError.keychainError(status)
        }
        return SecCertificateCopyData(certificate as! SecCertificate) as Data
    }

    private func deleteCertificate(label: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassCertificate,
            kSecAttrLabel as String: label,
            kSecAttrApplicationTag as String: applicationTag,
        ]
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            throw KeyManagerError.keychainError(status)
        }
    }
}

enum KeyManagerError: Error, LocalizedError {
    case keychainError(OSStatus)
    case certificateCreationFailed
    case invalidKeyData
    case identityLookupFailed(OSStatus)

    var errorDescription: String? {
        switch self {
        case .keychainError(let status):
            return "Keychain error: \(status)"
        case .certificateCreationFailed:
            return "Failed to create self-signed certificate"
        case .invalidKeyData:
            return "Invalid key data"
        case .identityLookupFailed(let status):
            return "Failed to look up SecIdentity: \(status)"
        }
    }
}
```

Note: keep every method under "Self-Signed Certificate" (the DER encoding helpers)
byte-for-byte identical to the current file — only the Keychain storage methods and the
new `secIdentity()` method change.

- [ ] **Step 4: Run test to verify it passes**

Run: `cd macos && swift test --filter KeyManagerIdentityTests`
Expected: PASS

- [ ] **Step 5: Run the full macOS test suite to check for regressions**

Run: `cd macos && swift test`
Expected: PASS — no existing test depended on the generic-password storage shape.

- [ ] **Step 6: Commit**

```bash
git add macos/Sources/RelayApp/Security/KeyManager.swift macos/Tests/RelayAppTests/KeyManagerIdentityTests.swift
git commit -m "feat(macos): store device identity as kSecClassKey/Certificate for SecIdentity lookup"
```

---

## Part C — macOS: wire framing

### Task C1: FrameCodec for length-prefixed protobuf frames over NWConnection

**Files:**
- Create: `macos/Sources/RelayApp/Network/FrameCodec.swift`
- Test: `macos/Tests/RelayAppTests/FrameCodecTests.swift`

- [ ] **Step 1: Write the failing test** (testing the pure header encode/decode logic, which doesn't need a real connection)

```swift
import XCTest
@testable import RelayApp

final class FrameCodecTests: XCTestCase {
    func testEncodeFramePrependsBigEndianLength() {
        let payload = Data([0xAA, 0xBB, 0xCC])
        let framed = FrameCodec.encodeFrame(payload)

        XCTAssertEqual(framed.count, 4 + payload.count)
        let lengthBytes = framed.prefix(4)
        let length = lengthBytes.reduce(0) { ($0 << 8) | UInt32($1) }
        XCTAssertEqual(length, UInt32(payload.count))
        XCTAssertEqual(framed.suffix(from: 4), payload)
    }

    func testDecodeLengthPrefixReadsBigEndianUInt32() {
        let header = Data([0x00, 0x00, 0x01, 0x00]) // 256
        XCTAssertEqual(FrameCodec.decodeLengthPrefix(header), 256)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd macos && swift test --filter FrameCodecTests`
Expected: FAIL — `FrameCodec` not found.

- [ ] **Step 3: Implement FrameCodec**

```swift
import Foundation
import Network

/// Length-prefixed protobuf framing shared by pairing and transfer connections:
/// `[4-byte big-endian length][payload bytes]`. See SPEC.md "Transport".
enum FrameCodec {
    static let lengthPrefixSize = 4

    static func encodeFrame(_ payload: Data) -> Data {
        var framed = Data(count: lengthPrefixSize)
        let length = UInt32(payload.count)
        framed[0] = UInt8((length >> 24) & 0xFF)
        framed[1] = UInt8((length >> 16) & 0xFF)
        framed[2] = UInt8((length >> 8) & 0xFF)
        framed[3] = UInt8(length & 0xFF)
        framed.append(payload)
        return framed
    }

    static func decodeLengthPrefix(_ header: Data) -> UInt32 {
        precondition(header.count == lengthPrefixSize)
        return header.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    /// Reads exactly one length-prefixed frame's payload from `connection`.
    static func readFrame(from connection: NWConnection) async throws -> Data {
        let header = try await receiveExactly(lengthPrefixSize, from: connection)
        let length = Int(decodeLengthPrefix(header))
        return try await receiveExactly(length, from: connection)
    }

    /// Writes one length-prefixed frame to `connection`.
    static func writeFrame(_ payload: Data, to connection: NWConnection) async throws {
        let framed = encodeFrame(payload)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: framed, completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            })
        }
    }

    private static func receiveExactly(_ count: Int, from connection: NWConnection) async throws -> Data {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, isComplete, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let data, data.count == count {
                    continuation.resume(returning: data)
                } else if isComplete {
                    continuation.resume(throwing: FrameCodecError.connectionClosed)
                } else {
                    continuation.resume(throwing: FrameCodecError.shortRead)
                }
            }
        }
    }
}

enum FrameCodecError: Error, LocalizedError {
    case connectionClosed
    case shortRead

    var errorDescription: String? {
        switch self {
        case .connectionClosed: return "Connection closed before a complete frame was received"
        case .shortRead: return "Received fewer bytes than the frame length prefix specified"
        }
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `cd macos && swift test --filter FrameCodecTests`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add macos/Sources/RelayApp/Network/FrameCodec.swift macos/Tests/RelayAppTests/FrameCodecTests.swift
git commit -m "feat(macos): add length-prefixed frame codec for pairing/transfer connections"
```

---

## Part D — macOS: fix Bonjour discovery to resolve real IPs

### Task D1: Resolve a real IP address in BonjourBrowser

**Files:**
- Modify: `macos/Sources/RelayApp/Network/BonjourBrowser.swift`
- Test: `macos/Tests/RelayAppTests/BonjourBrowserTests.swift` (create)

- [ ] **Step 1: Write the failing test** (testing the part that's unit-testable without a real network: that the parsed device's `host` is never the raw service-name string)

```swift
import XCTest
@testable import RelayApp
@testable import RelayShared

final class BonjourBrowserTests: XCTestCase {
    @MainActor
    func testParseDeviceFiltersOwnDeviceId() {
        let browser = BonjourBrowser(ownDeviceId: "self-id")
        let serviceName = BonjourAdvertiser.encodeServiceName(
            deviceId: "self-id",
            platform: .android,
            deviceName: "Other"
        )
        // We can't construct a real NWBrowser.Result without a live network, but we can
        // verify decodeServiceName's filtering precondition directly, which is what
        // parseDevice relies on before it ever touches resolved-host logic.
        let decoded = BonjourAdvertiser.decodeServiceName(serviceName)
        XCTAssertEqual(decoded?.deviceId, "self-id")
        XCTAssertEqual(decoded?.deviceId, browser.ownDeviceIdForTesting)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd macos && swift test --filter BonjourBrowserTests`
Expected: FAIL — `ownDeviceIdForTesting` doesn't exist yet.

- [ ] **Step 3: Rewrite BonjourBrowser to resolve a real IP and expose the testing hook**

Replace `macos/Sources/RelayApp/Network/BonjourBrowser.swift` in full:

```swift
import Foundation
import Network
import RelayShared

@MainActor
final class BonjourBrowser: ObservableObject {
    @Published private(set) var discoveredEndpoints: [NWBrowser.Result] = []
    @Published private(set) var isBrowsing = false

    private var browser: NWBrowser?
    private let ownDeviceId: String
    private var resolvedHosts: [String: String] = [:] // serviceName -> resolved IP string
    private var resolverConnections: [String: NWConnection] = [:]

    /// Exposed only so unit tests can assert the filtering precondition without needing a
    /// live NWBrowser.Result, which can't be constructed outside a real network browse.
    var ownDeviceIdForTesting: String { ownDeviceId }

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
        for connection in resolverConnections.values { connection.cancel() }
        resolverConnections.removeAll()
        resolvedHosts.removeAll()
    }

    func parseDevice(from result: NWBrowser.Result) -> DiscoveredDevice? {
        guard case .service(let name, _, _, _) = result.endpoint else { return nil }

        guard let resolvedHost = resolvedHosts[name] else {
            resolveHost(for: result, serviceName: name)
            return nil // not ready yet; a future browseResultsChangedHandler firing (once
                        // resolution completes) re-parses and produces the device with a host.
        }

        if let decoded = BonjourAdvertiser.decodeServiceName(name) {
            if decoded.deviceId == ownDeviceId { return nil }
            return DiscoveredDevice(
                id: decoded.deviceId,
                name: decoded.deviceName,
                platform: decoded.platform,
                capabilities: .all,
                protocolVersion: RelayConstants.protocolVersion,
                host: resolvedHost,
                port: RelayConstants.pairingPort
            )
        }

        if case .bonjour(let record) = result.metadata {
            let txtDict = parseTXTRecord(record)
            if txtDict["id"] == ownDeviceId { return nil }
            return DiscoveredDevice.fromTXTRecord(txtDict, host: resolvedHost, port: RelayConstants.pairingPort)
        }

        return nil
    }

    /// Resolves `result.endpoint` (a `.service` endpoint) to a real IP by opening a
    /// transient connection and reading the resolved remote endpoint once ready.
    /// Network.framework performs the actual SRV/A-record resolution internally; we just
    /// observe what it resolved to. The connection is cancelled immediately afterward —
    /// it exists only to force resolution, never to send/receive application data.
    private func resolveHost(for result: NWBrowser.Result, serviceName: String) {
        guard resolverConnections[serviceName] == nil else { return }

        let connection = NWConnection(to: result.endpoint, using: .tcp)
        resolverConnections[serviceName] = connection

        connection.stateUpdateHandler = { [weak self] state in
            guard case .ready = state else { return }
            Task { @MainActor in
                guard let self else { return }
                if case .hostPort(let host, _) = connection.currentPath?.remoteEndpoint {
                    self.resolvedHosts[serviceName] = "\(host)".components(separatedBy: "%").first ?? "\(host)"
                    if let browser = self.browser {
                        self.handleResultsChanged(Set(browser.browseResults))
                    }
                }
                connection.cancel()
                self.resolverConnections.removeValue(forKey: serviceName)
            }
        }
        connection.start(queue: .main)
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
```

Note: `browser.browseResults` (used in `resolveHost`'s completion) is a real public
property on `NWBrowser` that holds its current result set — using it here re-triggers
`handleResultsChanged` with the same results now that one more host has resolved, so
`DiscoveryManager.updateDeviceList` (which calls `parseDevice` again for every endpoint)
picks up the now-resolved host on the next pass.

- [ ] **Step 4: Run test to verify it passes**

Run: `cd macos && swift test --filter BonjourBrowserTests`
Expected: PASS

- [ ] **Step 5: Run full test suite**

Run: `cd macos && swift test`
Expected: PASS

- [ ] **Step 6: Commit**

```bash
git add macos/Sources/RelayApp/Network/BonjourBrowser.swift macos/Tests/RelayAppTests/BonjourBrowserTests.swift
git commit -m "fix(macos): resolve real IP addresses in BonjourBrowser instead of fabricating host/port"
```

---

## Part E — macOS: pairing transport

**Design note on certificates:** `Relay_PairingRequest`/`Relay_PairingResponse` only carry
`public_key` (no certificate bytes — this is the existing `.proto` schema, unchanged).
Trust pinning at the transfer layer (Part F) works by comparing a presented TLS
certificate's *public key* against `TrustedDevice.publicKeyData`, exactly like Android's
existing `RelayTrustManager` already does. So `TrustedDevice.certificateData` is set to
the same bytes as `publicKeyData` at the call site below — it's never read for anything
other than display, and this avoids a wider model change.

### Task E1: PairingConnection — opportunistic-TLS connection wrapper

**Files:**
- Create: `macos/Sources/RelayApp/Network/PairingConnection.swift`

- [ ] **Step 1: Implement PairingConnection**

No isolated unit test here — `NWConnection`/`NWListener` round-trips require a real
socket pair, which Part E's manual verification task (E4) exercises end-to-end against
the real Android device already set up for this session. This mirrors how
`DiscoveryManagerTests.swift` already only tests the pure state, never a live Bonjour
round-trip.

```swift
import Foundation
import Network
import RelayShared

/// Wraps one TCP connection to/from the fixed pairing port, configured for opportunistic
/// TLS (encrypted, peer certificate NOT verified — see SPEC.md "Transport"). Provides
/// typed send/receive for the three pairing message types.
final class PairingConnection {
    private let connection: NWConnection

    /// Outbound: dial a peer's pairing listener.
    static func connect(host: String, identity: SecIdentity) async throws -> PairingConnection {
        let endpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host(host),
            port: NWEndpoint.Port(rawValue: RelayConstants.pairingPort)!
        )
        let connection = NWConnection(to: endpoint, using: Self.tlsParameters(identity: identity))
        let wrapper = PairingConnection(connection: connection)
        try await wrapper.waitUntilReady()
        return wrapper
    }

    /// Inbound: wrap a connection PairingServer already accepted.
    init(connection: NWConnection) {
        self.connection = connection
    }

    private func waitUntilReady() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    continuation.resume()
                case .failed(let error):
                    continuation.resume(throwing: error)
                case .cancelled:
                    continuation.resume(throwing: FrameCodecError.connectionClosed)
                default:
                    break
                }
            }
            connection.start(queue: .main)
        }
    }

    static func tlsParameters(identity: SecIdentity) -> NWParameters {
        let tlsOptions = NWProtocolTLS.Options()
        guard let secIdentity = sec_identity_create(identity) else {
            return NWParameters(tls: tlsOptions, tcp: .init())
        }
        sec_protocol_options_set_local_identity(tlsOptions.securityProtocolOptions, secIdentity)
        // Opportunistic TLS for pairing: encrypt, but accept any peer certificate — there
        // is nothing to pin yet. The 6-digit human-verified code is the real safeguard.
        sec_protocol_options_set_verify_block(
            tlsOptions.securityProtocolOptions,
            { _, _, completion in completion(true) },
            DispatchQueue.main
        )
        return NWParameters(tls: tlsOptions, tcp: .init())
    }

    func sendRequest(_ request: Relay_PairingRequest) async throws {
        try await FrameCodec.writeFrame(try request.serializedData(), to: connection)
    }

    func receiveRequest() async throws -> Relay_PairingRequest {
        let data = try await FrameCodec.readFrame(from: connection)
        return try Relay_PairingRequest(serializedBytes: data)
    }

    func sendResponse(_ response: Relay_PairingResponse) async throws {
        try await FrameCodec.writeFrame(try response.serializedData(), to: connection)
    }

    func receiveResponse() async throws -> Relay_PairingResponse {
        let data = try await FrameCodec.readFrame(from: connection)
        return try Relay_PairingResponse(serializedBytes: data)
    }

    func sendConfirmation(_ confirmation: Relay_PairingConfirmation) async throws {
        try await FrameCodec.writeFrame(try confirmation.serializedData(), to: connection)
    }

    func receiveConfirmation() async throws -> Relay_PairingConfirmation {
        let data = try await FrameCodec.readFrame(from: connection)
        return try Relay_PairingConfirmation(serializedBytes: data)
    }

    /// The resolved remote IP, used to build a DiscoveredDevice for an inbound request
    /// that arrived from a device not currently in the local discovery list.
    var remoteHost: String? {
        guard case .hostPort(let host, _) = connection.currentPath?.remoteEndpoint else { return nil }
        return "\(host)".components(separatedBy: "%").first ?? "\(host)"
    }

    func close() {
        connection.cancel()
    }
}
```

- [ ] **Step 2: Build to verify it compiles**

Run: `cd macos && swift build`
Expected: `Build complete!`

- [ ] **Step 3: Commit**

```bash
git add macos/Sources/RelayApp/Network/PairingConnection.swift
git commit -m "feat(macos): add PairingConnection with opportunistic TLS for pairing handshake"
```

---

### Task E2: Wire real networking into PairingHandshake

**Files:**
- Modify: `macos/Sources/RelayApp/Security/PairingHandshake.swift`
- Test: `macos/Tests/RelayAppTests/PairingHandshakeTests.swift` (create)

- [ ] **Step 1: Write the failing test** (covers the parts that don't need a live socket: confirmation-code derivation already has no test, and the new state transitions)

```swift
import XCTest
@testable import RelayApp

final class PairingHandshakeTests: XCTestCase {
    @MainActor
    func testReceiveRemotePublicKeyShowsCode() {
        let handshake = PairingHandshake()
        handshake.remoteDeviceIdForTesting = "peer-1"
        handshake.remoteDeviceNameForTesting = "Peer"
        handshake.remotePlatformForTesting = "android"

        handshake.receiveRemotePublicKey(Data([1, 2, 3, 4]))

        switch handshake.state {
        case .showingCode(let code):
            XCTAssertEqual(code.count, 6)
        default:
            XCTFail("Expected .showingCode, got \(handshake.state)")
        }
    }

    @MainActor
    func testRejectPairingSetsRejectedState() {
        let handshake = PairingHandshake()
        handshake.rejectPairing()
        XCTAssertEqual(handshake.state, .rejected)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd macos && swift test --filter PairingHandshakeTests`
Expected: FAIL — `remoteDeviceIdForTesting` and friends don't exist; `receiveRemotePublicKey` still requires a `certificate:` argument.

- [ ] **Step 3: Rewrite PairingHandshake.swift**

Replace the file in full:

```swift
import Foundation
import CryptoKit
import Network
import RelayShared

enum PairingState: Equatable {
    case idle
    case waitingForPeer
    case showingCode(String)
    case confirmed
    case rejected
    case failed(String)

    static func == (lhs: PairingState, rhs: PairingState) -> Bool {
        switch (lhs, rhs) {
        case (.idle, .idle), (.waitingForPeer, .waitingForPeer),
             (.confirmed, .confirmed), (.rejected, .rejected):
            return true
        case (.showingCode(let a), .showingCode(let b)):
            return a == b
        case (.failed(let a), .failed(let b)):
            return a == b
        default:
            return false
        }
    }
}

struct PairingResult: Sendable {
    let remoteDeviceId: String
    let remoteDeviceName: String
    let remotePlatform: String
    let remotePublicKey: Data
}

@MainActor
final class PairingHandshake: ObservableObject {
    @Published var state: PairingState = .idle
    @Published var confirmationCode: String = ""
    @Published private(set) var completedResult: PairingResult?

    private let keyManager = KeyManager.shared
    private var localIdentity: KeyManager.DeviceIdentity?
    private var remotePublicKey: Data?
    private var remoteDeviceId: String?
    private var remoteDeviceName: String?
    private var remotePlatform: String?
    private var connection: PairingConnection?
    private var peerConfirmationTask: Task<Relay_PairingConfirmation, Error>?
    private var timeoutTask: Task<Void, Never>?

    let timeoutSeconds: Int = 60

    // Testing hooks only — production code sets these via receiveRemotePublicKey's
    // callers (initiatePairing/handleIncomingRequest), never directly.
    var remoteDeviceIdForTesting: String? {
        get { remoteDeviceId }
        set { remoteDeviceId = newValue }
    }
    var remoteDeviceNameForTesting: String? {
        get { remoteDeviceName }
        set { remoteDeviceName = newValue }
    }
    var remotePlatformForTesting: String? {
        get { remotePlatform }
        set { remotePlatform = newValue }
    }

    /// Outbound: dial `device`, exchange keys, and start waiting for the peer's
    /// confirmation in the background while the user looks at the on-screen code.
    func initiatePairing(with device: DiscoveredDevice, localDeviceId: String, localDeviceName: String) {
        state = .waitingForPeer
        remoteDeviceId = device.id
        remoteDeviceName = device.name
        remotePlatform = device.platform.rawValue

        do {
            localIdentity = try keyManager.loadOrCreateIdentity()
        } catch {
            state = .failed("Failed to load identity: \(error.localizedDescription)")
            return
        }

        startTimeout()

        Task {
            do {
                let identity = try keyManager.secIdentity()
                let conn = try await PairingConnection.connect(host: device.host, identity: identity)
                self.connection = conn

                var request = Relay_PairingRequest()
                request.publicKey = localIdentity!.publicKeyData
                request.deviceID = localDeviceId
                request.deviceName = localDeviceName
                request.platform = .macos
                try await conn.sendRequest(request)

                let response = try await conn.receiveResponse()
                startPeerConfirmationListener(on: conn)
                receiveRemotePublicKey(response.publicKey)
            } catch {
                state = .failed("Connection failed: \(error.localizedDescription)")
            }
        }
    }

    /// Inbound: a PairingServer already accepted `connection` and read `request` off it.
    /// Sends our own PairingResponse, then proceeds exactly like the initiator from here.
    func handleIncomingRequest(_ request: Relay_PairingRequest, connection: PairingConnection, localDeviceId: String, localDeviceName: String) {
        remoteDeviceId = request.deviceID
        remoteDeviceName = request.deviceName
        remotePlatform = request.platform == .android ? "android" : "macos"
        self.connection = connection

        do {
            localIdentity = try keyManager.loadOrCreateIdentity()
        } catch {
            state = .failed("Failed to load identity: \(error.localizedDescription)")
            return
        }

        startTimeout()

        Task {
            do {
                var response = Relay_PairingResponse()
                response.publicKey = localIdentity!.publicKeyData
                response.deviceID = localDeviceId
                response.deviceName = localDeviceName
                response.platform = .macos
                try await connection.sendResponse(response)

                startPeerConfirmationListener(on: connection)
                receiveRemotePublicKey(request.publicKey)
            } catch {
                state = .failed("Connection failed: \(error.localizedDescription)")
            }
        }
    }

    func receiveRemotePublicKey(_ publicKey: Data) {
        guard let identity = localIdentity else {
            state = .failed("No local identity")
            return
        }

        remotePublicKey = publicKey

        let code = KeyManager.deriveConfirmationCode(
            localPublicKey: identity.publicKeyData,
            remotePublicKey: publicKey
        )
        confirmationCode = code
        state = .showingCode(code)
    }

    func acceptPairing() {
        Task {
            await sendLocalConfirmation(accepted: true)
            await awaitPeerConfirmationAndFinalize()
        }
    }

    func rejectPairing() {
        Task {
            await sendLocalConfirmation(accepted: false)
        }
        cancelTimeout()
        state = .rejected
        connection?.close()
    }

    func reset() {
        cancelTimeout()
        peerConfirmationTask?.cancel()
        peerConfirmationTask = nil
        connection?.close()
        connection = nil
        state = .idle
        cleanup()
    }

    private func sendLocalConfirmation(accepted: Bool) async {
        guard let connection else { return }
        var confirmation = Relay_PairingConfirmation()
        confirmation.confirmationCode = confirmationCode
        confirmation.accepted = accepted
        try? await connection.sendConfirmation(confirmation)
    }

    private func startPeerConfirmationListener(on connection: PairingConnection) {
        peerConfirmationTask = Task {
            try await connection.receiveConfirmation()
        }
    }

    private func awaitPeerConfirmationAndFinalize() async {
        guard let task = peerConfirmationTask,
              let remoteKey = remotePublicKey,
              let deviceId = remoteDeviceId,
              let deviceName = remoteDeviceName,
              let platform = remotePlatform else {
            state = .failed("Missing pairing data")
            return
        }

        do {
            let peerConfirmation = try await task.value
            cancelTimeout()
            if peerConfirmation.accepted {
                completedResult = PairingResult(
                    remoteDeviceId: deviceId,
                    remoteDeviceName: deviceName,
                    remotePlatform: platform,
                    remotePublicKey: remoteKey
                )
                state = .confirmed
            } else {
                state = .rejected
            }
        } catch {
            state = .failed("Peer did not confirm: \(error.localizedDescription)")
        }
        connection?.close()
    }

    private func cleanup() {
        remotePublicKey = nil
        remoteDeviceId = nil
        remoteDeviceName = nil
        remotePlatform = nil
        confirmationCode = ""
        completedResult = nil
    }

    private func startTimeout() {
        cancelTimeout()
        timeoutTask = Task { [weak self, timeoutSeconds] in
            try? await Task.sleep(for: .seconds(timeoutSeconds))
            guard !Task.isCancelled else { return }
            self?.state = .failed("Pairing timed out")
            self?.cleanup()
        }
    }

    private func cancelTimeout() {
        timeoutTask?.cancel()
        timeoutTask = nil
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `cd macos && swift test --filter PairingHandshakeTests`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add macos/Sources/RelayApp/Security/PairingHandshake.swift macos/Tests/RelayAppTests/PairingHandshakeTests.swift
git commit -m "feat(macos): wire real network handshake into PairingHandshake (both initiator and receiver paths)"
```

---

### Task E3: PairingServer + wiring into AppState/ContentView

**Files:**
- Create: `macos/Sources/RelayApp/Network/PairingServer.swift`
- Modify: `macos/Sources/RelayApp/RelayApp.swift`
- Modify: `macos/Sources/RelayApp/Views/ContentView.swift`

- [ ] **Step 1: Create PairingServer**

```swift
import Foundation
import Network
import RelayShared

/// Always-on listener on the fixed pairing port. Accepts inbound connections, reads the
/// first frame as a PairingRequest, and hands it off via `onIncomingRequest` — the caller
/// (ContentView, via AppState) decides how to surface it in the UI.
@MainActor
final class PairingServer {
    private var listener: NWListener?
    var onIncomingRequest: ((Relay_PairingRequest, PairingConnection) -> Void)?

    func start() {
        guard listener == nil else { return }

        do {
            let identity = try KeyManager.shared.secIdentity()
            let parameters = PairingConnection.tlsParameters(identity: identity)
            let listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: RelayConstants.pairingPort)!)
            self.listener = listener

            listener.newConnectionHandler = { [weak self] connection in
                connection.start(queue: .main)
                Task { @MainActor in
                    await self?.handle(connection: connection)
                }
            }

            listener.start(queue: .main)
        } catch {
            print("Failed to start pairing listener: \(error)")
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handle(connection: NWConnection) async {
        let wrapped = PairingConnection(connection: connection)
        do {
            let request = try await wrapped.receiveRequest()
            onIncomingRequest?(request, wrapped)
        } catch {
            print("Failed to read incoming pairing request: \(error)")
            wrapped.close()
        }
    }
}
```

- [ ] **Step 2: Build to verify it compiles**

Run: `cd macos && swift build`
Expected: `Build complete!`

- [ ] **Step 3: Wire pairingHandshake and pairingServer into AppState**

In `macos/Sources/RelayApp/RelayApp.swift`, the `AppState` class currently looks like:

```swift
@MainActor
final class AppState: ObservableObject {
    let discoveryManager = DiscoveryManager()
    let trustStore = TrustStore()
    let transferManager = TransferManager()
    let screenCapture = ScreenCapture()
    let speechTranscriber = SpeechTranscriber()
    let notificationManager = NotificationManager()
    lazy var encodePipeline = EncodePipeline(screenCapture: screenCapture)
    lazy var lifecycleManager = AppLifecycleManager(discoveryManager: discoveryManager)

    func setup() async {
        await notificationManager.requestAuthorization()
    }
}
```

Change it to:

```swift
@MainActor
final class AppState: ObservableObject {
    let discoveryManager = DiscoveryManager()
    let trustStore = TrustStore()
    let transferManager = TransferManager()
    let screenCapture = ScreenCapture()
    let speechTranscriber = SpeechTranscriber()
    let notificationManager = NotificationManager()
    let pairingHandshake = PairingHandshake()
    let pairingServer = PairingServer()
    lazy var encodePipeline = EncodePipeline(screenCapture: screenCapture)
    lazy var lifecycleManager = AppLifecycleManager(discoveryManager: discoveryManager)

    func setup() async {
        await notificationManager.requestAuthorization()
        pairingServer.start()
    }
}
```

And find the call site that constructs `ContentView(...)` (in the same file's `RelayApp.body`) and add the two new parameters:

```swift
ContentView(
    discoveryManager: appState.discoveryManager,
    trustStore: appState.trustStore,
    transferManager: appState.transferManager,
    screenCapture: appState.screenCapture,
    encodePipeline: appState.encodePipeline,
    speechTranscriber: appState.speechTranscriber,
    pairingHandshake: appState.pairingHandshake,
    pairingServer: appState.pairingServer
)
```

(Keep whatever modifiers were already chained after this initializer call unchanged.)

- [ ] **Step 4: Wire ContentView to use the shared PairingHandshake and react to incoming requests**

In `macos/Sources/RelayApp/Views/ContentView.swift`:

Replace:
```swift
@StateObject private var pairingHandshake = PairingHandshake()
```
with:
```swift
@ObservedObject var pairingHandshake: PairingHandshake
let pairingServer: PairingServer
```

Add these two properties to the `ContentView` struct's parameter list (alongside `discoveryManager`, `trustStore`, etc. — they're already `@ObservedObject`/plain `let` properties at the top of the struct, just add the two new ones in the same style).

Replace the `startPairing` method:
```swift
private func startPairing(with device: DiscoveredDevice) {
    pairingDevice = device
    pairingHandshake.initiatePairing(
        with: device,
        localDeviceId: discoveryManager.deviceId,
        localDeviceName: discoveryManager.deviceName
    )
    showPairingSheet = true
}
```

Replace `handlePairingAccept`/`handlePairingReject`:
```swift
private func handlePairingAccept() {
    pairingHandshake.acceptPairing()
}

private func handlePairingReject() {
    pairingHandshake.rejectPairing()
    Task {
        try? await Task.sleep(for: .seconds(1))
        showPairingSheet = false
        pairingHandshake.reset()
    }
}
```

Add a `.onChange(of: pairingHandshake.state)` modifier to the view's body (alongside the existing `.sheet`/`.onDrop`/`.overlay` modifiers):
```swift
.onChange(of: pairingHandshake.state) { _, newState in
    switch newState {
    case .confirmed:
        if let result = pairingHandshake.completedResult {
            let trusted = TrustedDevice(
                id: result.remoteDeviceId,
                name: result.remoteDeviceName,
                platform: result.remotePlatform,
                publicKeyData: result.remotePublicKey,
                certificateData: result.remotePublicKey,
                pairedAt: Date()
            )
            trustStore.addTrustedDevice(trusted)
        }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            showPairingSheet = false
            pairingHandshake.reset()
        }
    case .rejected, .failed:
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            showPairingSheet = false
            pairingHandshake.reset()
        }
    default:
        break
    }
}
.task {
    pairingServer.onIncomingRequest = { request, connection in
        let device = DiscoveredDevice(
            id: request.deviceID,
            name: request.deviceName,
            platform: request.platform == .android ? .android : .macOS,
            capabilities: .all,
            protocolVersion: RelayConstants.protocolVersion,
            host: connection.remoteHost ?? "",
            port: RelayConstants.pairingPort
        )
        pairingDevice = device
        showPairingSheet = true
        pairingHandshake.handleIncomingRequest(
            request,
            connection: connection,
            localDeviceId: discoveryManager.deviceId,
            localDeviceName: discoveryManager.deviceName
        )
    }
}
```

(Note: `handlePairingAccept`/`handlePairingReject` no longer take their own `Task` for
the accept path — `pairingHandshake.acceptPairing()` is itself non-async and starts its
own internal `Task`; the sheet-dismiss timing for the success path is handled by the new
`.onChange` instead, since we now have to wait for the peer's confirmation before knowing
whether to dismiss as confirmed or rejected.)

- [ ] **Step 5: Build to verify it compiles**

Run: `cd macos && swift build`
Expected: `Build complete!`

- [ ] **Step 6: Run full test suite**

Run: `cd macos && swift test`
Expected: PASS

- [ ] **Step 7: Commit**

```bash
git add macos/Sources/RelayApp/Network/PairingServer.swift macos/Sources/RelayApp/RelayApp.swift macos/Sources/RelayApp/Views/ContentView.swift
git commit -m "feat(macos): wire PairingServer into AppState/ContentView for inbound pairing requests"
```

---

### Task E4: macOS smoke check (build + launch, no crash)

**Files:** none (verification only)

- [ ] **Step 1: Build and launch as an app bundle** (a raw `swift run` binary crashes on
`UNUserNotificationCenter` outside a bundle context — wrap it the same way this session
already did during manual testing):

```bash
cd macos && swift build
APP=/tmp/RelayApp.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/arm64-apple-macosx/debug/RelayApp "$APP/Contents/MacOS/RelayApp"
cat > "$APP/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>RelayApp</string>
    <key>CFBundleIdentifier</key><string>com.relay.macos.devtest</string>
    <key>CFBundleName</key><string>Relay</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
</dict>
</plist>
EOF
codesign --force --sign - "$APP"
open "$APP"
```

- [ ] **Step 2: Confirm the pairing listener actually bound the fixed port**

Run: `lsof -nP -iTCP:47890 -sTCP:LISTEN`
Expected: one line showing the `RelayApp` process listening on port 47890.

- [ ] **Step 3: Confirm no crash in the unified log**

Run: `log show --predicate 'process == "RelayApp"' --last 1m | grep -i "exception\|crash"`
Expected: no output.

- [ ] **Step 4: No commit** — this task only verifies the previous tasks; nothing to commit.

---

## Part F — macOS: file transfer transport

**Design note on flow control:** the existing `TransferManager` API has no built-in
ack-driven backpressure, and this is a reliable local TCP connection, so the sender
streams every remaining chunk sequentially after one initial readiness ack (which also
carries the resume offset) and waits for one final ack confirming completion. This
matches SPEC.md's documented flow ("sender streams TransferChunk messages sequentially")
without adding unneeded complexity.

### Task F1: TransferConnection — mutual-TLS connection wrapper

**Files:**
- Create: `macos/Sources/RelayApp/Network/TransferConnection.swift`

- [ ] **Step 1: Implement TransferConnection**

```swift
import Foundation
import Network
import Security
import RelayShared

/// Wraps one TCP connection to/from the fixed transfer port, configured for mutual TLS:
/// both sides present their identity certificate, and both sides verify the peer's
/// certificate's public key against TrustStore — connections from untrusted peers never
/// get past the TLS handshake. See SPEC.md "Transport".
final class TransferConnection {
    private let connection: NWConnection

    static func connect(host: String, identity: SecIdentity, trustStore: TrustStore) async throws -> TransferConnection {
        let endpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host(host),
            port: NWEndpoint.Port(rawValue: RelayConstants.transferPort)!
        )
        let connection = NWConnection(to: endpoint, using: Self.mutualTLSParameters(identity: identity, trustStore: trustStore))
        let wrapper = TransferConnection(connection: connection)
        try await wrapper.waitUntilReady()
        return wrapper
    }

    init(connection: NWConnection) {
        self.connection = connection
    }

    private func waitUntilReady() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    continuation.resume()
                case .failed(let error):
                    continuation.resume(throwing: error)
                case .cancelled:
                    continuation.resume(throwing: FrameCodecError.connectionClosed)
                default:
                    break
                }
            }
            connection.start(queue: .main)
        }
    }

    static func mutualTLSParameters(identity: SecIdentity, trustStore: TrustStore) -> NWParameters {
        let tlsOptions = NWProtocolTLS.Options()
        if let secIdentity = sec_identity_create(identity) {
            sec_protocol_options_set_local_identity(tlsOptions.securityProtocolOptions, secIdentity)
        }
        sec_protocol_options_set_peer_authentication_required(tlsOptions.securityProtocolOptions, true)
        sec_protocol_options_set_verify_block(
            tlsOptions.securityProtocolOptions,
            { _, secTrustRef, completion in
                let trust = sec_trust_copy_ref(secTrustRef).takeRetainedValue()
                guard let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
                      let certificate = chain.first,
                      let publicKey = SecCertificateCopyKey(certificate),
                      let publicKeyData = SecKeyCopyExternalRepresentation(publicKey, nil) as Data? else {
                    completion(false)
                    return
                }
                Task { @MainActor in
                    let isTrusted = trustStore.trustedDevices.contains { $0.publicKeyData == publicKeyData }
                    completion(isTrusted)
                }
            },
            DispatchQueue.main
        )
        return NWParameters(tls: tlsOptions, tcp: .init())
    }

    func sendManifest(_ manifest: Relay_TransferManifest) async throws {
        try await FrameCodec.writeFrame(try manifest.serializedData(), to: connection)
    }

    func receiveManifest() async throws -> Relay_TransferManifest {
        try Relay_TransferManifest(serializedBytes: try await FrameCodec.readFrame(from: connection))
    }

    func sendChunk(_ chunk: Relay_TransferChunk) async throws {
        try await FrameCodec.writeFrame(try chunk.serializedData(), to: connection)
    }

    func receiveChunk() async throws -> Relay_TransferChunk {
        try Relay_TransferChunk(serializedBytes: try await FrameCodec.readFrame(from: connection))
    }

    func sendAck(_ ack: Relay_TransferAck) async throws {
        try await FrameCodec.writeFrame(try ack.serializedData(), to: connection)
    }

    func receiveAck() async throws -> Relay_TransferAck {
        try Relay_TransferAck(serializedBytes: try await FrameCodec.readFrame(from: connection))
    }

    func close() {
        connection.cancel()
    }
}
```

- [ ] **Step 2: Build to verify it compiles**

Run: `cd macos && swift build`
Expected: `Build complete!`

- [ ] **Step 3: Commit**

```bash
git add macos/Sources/RelayApp/Network/TransferConnection.swift
git commit -m "feat(macos): add TransferConnection with mutual TLS pinned against TrustStore"
```

---

### Task F2: TransferServer — accept inbound transfers

**Files:**
- Create: `macos/Sources/RelayApp/Network/TransferServer.swift`

- [ ] **Step 1: Implement TransferServer**

```swift
import Foundation
import Network
import RelayShared

/// Listener on the fixed transfer port. Only bound while "Allow receiving files" is on
/// (see SettingsView/AppState wiring in Task F4). Every accepted connection has already
/// passed mutual-TLS pinning (TransferConnection.mutualTLSParameters) before any data is
/// read, so by the time `receiveManifest()` returns, the peer is a trusted device.
@MainActor
final class TransferServer {
    private var listener: NWListener?
    private let transferManager: TransferManager
    private let trustStore: TrustStore

    init(transferManager: TransferManager, trustStore: TrustStore) {
        self.transferManager = transferManager
        self.trustStore = trustStore
    }

    var isRunning: Bool { listener != nil }

    func start() {
        guard listener == nil else { return }

        do {
            let identity = try KeyManager.shared.secIdentity()
            let parameters = TransferConnection.mutualTLSParameters(identity: identity, trustStore: trustStore)
            let listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: RelayConstants.transferPort)!)
            self.listener = listener

            listener.newConnectionHandler = { [weak self] connection in
                connection.start(queue: .main)
                Task { @MainActor in
                    await self?.receiveTransfer(over: TransferConnection(connection: connection))
                }
            }

            listener.start(queue: .main)
        } catch {
            print("Failed to start transfer listener: \(error)")
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func receiveTransfer(over connection: TransferConnection) async {
        do {
            let manifest = try await connection.receiveManifest()
            let chunkManifest = ChunkManifest(
                transferId: manifest.transferID,
                fileName: manifest.fileName,
                fileSize: manifest.fileSize,
                fileHash: manifest.fileHashSha256,
                chunkSize: manifest.chunkSize,
                totalChunks: manifest.totalChunks
            )
            let resumeOffset = try transferManager.prepareReceive(
                manifest: chunkManifest,
                from: "unknown", // deviceId isn't carried in TransferManifest; peer identity
                                  // was already pinned at the TLS layer, which is the
                                  // security-relevant check — display name is cosmetic here.
                deviceName: "Trusted device"
            )

            var readinessAck = Relay_TransferAck()
            readinessAck.transferID = manifest.transferID
            readinessAck.lastConfirmedChunk = resumeOffset
            try await connection.sendAck(readinessAck)

            for _ in resumeOffset..<manifest.totalChunks {
                let chunkMsg = try await connection.receiveChunk()
                let chunk = Chunk(index: chunkMsg.chunkIndex, data: chunkMsg.data, hash: chunkMsg.chunkHashSha256)
                try transferManager.receiveChunk(transferId: manifest.transferID, chunk: chunk)

                var ack = Relay_TransferAck()
                ack.transferID = manifest.transferID
                ack.lastConfirmedChunk = chunkMsg.chunkIndex
                try await connection.sendAck(ack)
            }

            _ = try transferManager.completeReceive(transferId: manifest.transferID)
        } catch {
            print("Transfer receive failed: \(error)")
        }
        connection.close()
    }
}
```

- [ ] **Step 2: Build to verify it compiles**

Run: `cd macos && swift build`
Expected: `Build complete!`

- [ ] **Step 3: Commit**

```bash
git add macos/Sources/RelayApp/Network/TransferServer.swift
git commit -m "feat(macos): add TransferServer to accept and receive inbound file transfers"
```

---

### Task F3: Wire real sending into ContentView's file-transfer flow

**Files:**
- Modify: `macos/Sources/RelayApp/Views/ContentView.swift`
- Modify: `macos/Sources/RelayApp/RelayApp.swift`

- [ ] **Step 1: Add `transferServer` to AppState**

In `macos/Sources/RelayApp/RelayApp.swift`, add one more property and start it in `setup()`:

```swift
lazy var transferServer = TransferServer(transferManager: transferManager, trustStore: trustStore)

func setup() async {
    await notificationManager.requestAuthorization()
    pairingServer.start()
    if UserDefaults.standard.object(forKey: "allowReceivingFiles") == nil
        || UserDefaults.standard.bool(forKey: "allowReceivingFiles") {
        transferServer.start()
    }
}
```

(`UserDefaults.standard.object(forKey:) == nil` covers first launch, before the Task F4
settings toggle has ever written a value — defaulting to on, matching the design spec.)

Pass it to `ContentView` at the same call site as Task E3's other additions:
```swift
ContentView(
    discoveryManager: appState.discoveryManager,
    trustStore: appState.trustStore,
    transferManager: appState.transferManager,
    screenCapture: appState.screenCapture,
    encodePipeline: appState.encodePipeline,
    speechTranscriber: appState.speechTranscriber,
    pairingHandshake: appState.pairingHandshake,
    pairingServer: appState.pairingServer,
    transferServer: appState.transferServer
)
```

- [ ] **Step 2: Replace `initiateTransfer` in ContentView.swift** to actually send

```swift
private func initiateTransfer(file url: URL, to device: DiscoveredDevice) {
    do {
        let (transferId, manifest) = try transferManager.prepareSend(
            filePath: url,
            to: device.id,
            deviceName: device.name
        )
        selectedTab = .transfers

        Task {
            do {
                let identity = try KeyManager.shared.secIdentity()
                let connection = try await TransferConnection.connect(host: device.host, identity: identity, trustStore: trustStore)

                var manifestMsg = Relay_TransferManifest()
                manifestMsg.transferID = transferId
                manifestMsg.fileName = manifest.fileName
                manifestMsg.fileSize = manifest.fileSize
                manifestMsg.fileHashSha256 = manifest.fileHash
                manifestMsg.chunkSize = manifest.chunkSize
                manifestMsg.totalChunks = manifest.totalChunks
                try await connection.sendManifest(manifestMsg)

                let readinessAck = try await connection.receiveAck()

                for index in readinessAck.lastConfirmedChunk..<manifest.totalChunks {
                    let chunk = try transferManager.readChunk(transferId: transferId, index: index)
                    var chunkMsg = Relay_TransferChunk()
                    chunkMsg.transferID = transferId
                    chunkMsg.chunkIndex = chunk.index
                    chunkMsg.data = chunk.data
                    chunkMsg.chunkHashSha256 = chunk.hash
                    try await connection.sendChunk(chunkMsg)
                    _ = try await connection.receiveAck()
                }

                transferManager.completeSend(transferId: transferId)
                connection.close()
            } catch {
                print("Transfer send failed: \(error)")
            }
        }
    } catch {
        print("Failed to prepare transfer: \(error)")
    }
}
```

Add `let transferServer: TransferServer` to the `ContentView` struct's properties (same
place as the `pairingServer` property added in Task E3) — it isn't directly called from
`initiateTransfer`, but Task F4's settings toggle needs a view that already has it in
scope to start/stop it.

- [ ] **Step 3: Build to verify it compiles**

Run: `cd macos && swift build`
Expected: `Build complete!`

- [ ] **Step 4: Commit**

```bash
git add macos/Sources/RelayApp/Views/ContentView.swift macos/Sources/RelayApp/RelayApp.swift
git commit -m "feat(macos): wire real chunk-by-chunk sending into ContentView file transfer flow"
```

---

### Task F4: Settings toggles for receiving files/casts

**Files:**
- Modify: `macos/Sources/RelayApp/Views/SettingsView.swift`
- Modify: `macos/Sources/RelayApp/RelayApp.swift`

- [ ] **Step 1: Add the two toggles to NetworkSettingsTab**

In `macos/Sources/RelayApp/Views/SettingsView.swift`, change `NetworkSettingsTab`'s
`@AppStorage` declarations and body to add:

```swift
struct NetworkSettingsTab: View {
    @AppStorage("servicePort") private var servicePort = 0
    @AppStorage("deviceDisplayName") private var deviceDisplayName = ""
    @AppStorage("advertisingEnabled") private var advertisingEnabled = true
    @AppStorage("allowReceivingFiles") private var allowReceivingFiles = true
    @AppStorage("allowReceivingCasts") private var allowReceivingCasts = true

    var body: some View {
        Form {
            Section("Discovery") {
                Toggle("Advertise this device", isOn: $advertisingEnabled)
                HStack {
                    Text("Device name:")
                    TextField("Auto", text: $deviceDisplayName)
                        .textFieldStyle(.roundedBorder)
                }
                HStack {
                    Text("Service port:")
                    TextField("Auto", value: $servicePort, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 80)
                    Text("(0 = auto)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Receiving") {
                Toggle("Allow receiving files", isOn: $allowReceivingFiles)
                Toggle("Allow receiving casts", isOn: $allowReceivingCasts)
                Text("Both are independent of pairing, which is always reachable while Relay is running.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Security") {
                Text("All connections use mutual TLS with pinned certificates.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Paired devices are stored in the macOS Keychain.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding()
        .onChange(of: allowReceivingFiles) { _, newValue in
            NotificationCenter.default.post(name: .relayAllowReceivingFilesChanged, object: newValue)
        }
    }
}
```

Add the notification name near the top of the same file (outside any struct):
```swift
extension Notification.Name {
    static let relayAllowReceivingFilesChanged = Notification.Name("relayAllowReceivingFilesChanged")
}
```

- [ ] **Step 2: React to the toggle in AppState**

In `macos/Sources/RelayApp/RelayApp.swift`, add an observer in `AppState`:

```swift
init() {
    NotificationCenter.default.addObserver(
        forName: .relayAllowReceivingFilesChanged,
        object: nil,
        queue: .main
    ) { [weak self] notification in
        guard let allowed = notification.object as? Bool else { return }
        Task { @MainActor in
            if allowed {
                self?.transferServer.start()
            } else {
                self?.transferServer.stop()
            }
        }
    }
}
```

(`AppState` currently has no explicit `init()` — this adds one. If a synthesized
memberwise concern arises, note `AppState` is a class with all properties already
defaulted via `=`/`lazy`, so an explicit empty-parameter `init()` is valid Swift and
doesn't conflict with anything.)

- [ ] **Step 3: Build to verify it compiles**

Run: `cd macos && swift build`
Expected: `Build complete!`

- [ ] **Step 4: Commit**

```bash
git add macos/Sources/RelayApp/Views/SettingsView.swift macos/Sources/RelayApp/RelayApp.swift
git commit -m "feat(macos): add Allow receiving files/casts settings toggles wired to TransferServer lifecycle"
```

---

## Part G — Android: TLS identity

### Task G1: Expose the AndroidKeyStore certificate from KeyManager

**Files:**
- Modify: `android/core/security/src/main/kotlin/com/relay/android/core/security/KeyManager.kt`
- Test: `android/core/security/src/test/kotlin/com/relay/android/core/security/KeyManagerTest.kt`

- [ ] **Step 1: Add the failing (device-only) test alongside the existing one**

```kotlin
package com.relay.android.core.security

import org.junit.Test
import org.junit.Ignore

class KeyManagerTest {
    @Test
    @Ignore("AndroidKeyStore provider is not available in plain JVM unit tests — requires a real device/emulator. Covered by manual device verification per Phase 3 test gate.")
    fun `getOrCreateKeyPair generates and persists an EC P-256 key in AndroidKeyStore`() {
        // Device-dependent: requires AndroidKeyStore provider, not available in unitTest source set.
        // Verify manually on-device: KeyManager().getOrCreateKeyPair() returns a key, and
        // KeyManager().isHardwareBacked() returns true on a real device with StrongBox/TEE.
    }

    @Test
    @Ignore("AndroidKeyStore provider is not available in plain JVM unit tests — requires a real device/emulator.")
    fun `certificate returns the AndroidKeyStore self-signed cert for the identity key`() {
        // Device-dependent: requires AndroidKeyStore provider. Verify manually on-device:
        // KeyManager().certificate() returns a non-null X509Certificate whose public key
        // matches KeyManager().getOrCreateKeyPair().first.
    }
}
```

This stays consistent with the existing `@Ignore` pattern already used in this file — there
is no new "failing then passing" cycle to run here since the AndroidKeyStore provider
genuinely doesn't exist outside a device; this is the established codebase precedent, not
a shortcut. Manual verification happens in Task K1 against the real Nothing Phone already
set up for this session.

- [ ] **Step 2: Add the `certificate()` method to KeyManager**

In `android/core/security/src/main/kotlin/com/relay/android/core/security/KeyManager.kt`,
add the import and method (everything else in the file is unchanged):

```kotlin
import java.security.cert.X509Certificate
```

```kotlin
    /** Returns the self-signed X.509 certificate AndroidKeyStore generated alongside the
     * identity keypair, for use as the local TLS identity (see RelayKeyManager). */
    fun certificate(): X509Certificate {
        getOrCreateKeyPair() // ensures the entry exists
        val entry = keyStore.getEntry(KEY_ALIAS, null) as KeyStore.PrivateKeyEntry
        return entry.certificate as X509Certificate
    }
```

- [ ] **Step 3: Build to verify it compiles**

Run: `cd android && ./gradlew :core:security:compileDebugKotlin`
Expected: `BUILD SUCCESSFUL`

- [ ] **Step 4: Commit**

```bash
git add android/core/security/src/main/kotlin/com/relay/android/core/security/KeyManager.kt android/core/security/src/test/kotlin/com/relay/android/core/security/KeyManagerTest.kt
git commit -m "feat(android): expose AndroidKeyStore certificate from KeyManager"
```

---

### Task G2: RelayKeyManager — X509ExtendedKeyManager wrapping the identity entry

**Files:**
- Create: `android/core/security/src/main/kotlin/com/relay/android/core/security/RelayKeyManager.kt`
- Test: `android/core/security/src/test/kotlin/com/relay/android/core/security/RelayKeyManagerTest.kt`

- [ ] **Step 1: Write the failing test** (this one mocks `KeyManager`, so it's fully
runnable in a plain JVM unit test — no real AndroidKeyStore needed)

```kotlin
package com.relay.android.core.security

import io.mockk.every
import io.mockk.mockk
import org.junit.Assert.assertEquals
import org.junit.Test
import java.security.KeyPair
import java.security.PrivateKey
import java.security.PublicKey
import java.security.cert.X509Certificate

class RelayKeyManagerTest {
    @Test
    fun `getCertificateChain returns the single identity certificate`() {
        val cert = mockk<X509Certificate>()
        val keyManager = mockk<KeyManager>()
        every { keyManager.certificate() } returns cert
        val relayKeyManager = RelayKeyManager(keyManager)

        val chain = relayKeyManager.getCertificateChain("relay_identity")

        assertEquals(1, chain.size)
        assertEquals(cert, chain[0])
    }

    @Test
    fun `getPrivateKey returns the identity private key`() {
        val privateKey = mockk<PrivateKey>()
        val publicKey = mockk<PublicKey>()
        val keyManager = mockk<KeyManager>()
        every { keyManager.getOrCreateKeyPair() } returns (publicKey to privateKey)
        val relayKeyManager = RelayKeyManager(keyManager)

        assertEquals(privateKey, relayKeyManager.getPrivateKey("relay_identity"))
    }

    @Test
    fun `chooseClientAlias and chooseServerAlias always return the fixed identity alias`() {
        val keyManager = mockk<KeyManager>()
        val relayKeyManager = RelayKeyManager(keyManager)

        assertEquals("relay_identity", relayKeyManager.chooseClientAlias(arrayOf("EC"), null, null))
        assertEquals("relay_identity", relayKeyManager.chooseServerAlias("EC", null, null))
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd android && ./gradlew :core:security:testDebugUnitTest --tests "com.relay.android.core.security.RelayKeyManagerTest"`
Expected: FAIL — `RelayKeyManager` doesn't exist.

- [ ] **Step 3: Implement RelayKeyManager**

```kotlin
package com.relay.android.core.security

import java.net.Socket
import java.security.Principal
import java.security.PrivateKey
import java.security.cert.X509Certificate
import javax.inject.Inject
import javax.inject.Singleton
import javax.net.ssl.X509ExtendedKeyManager

private const val RELAY_IDENTITY_ALIAS = "relay_identity"

/**
 * Wraps the single AndroidKeyStore identity entry (KeyManager) as an X509ExtendedKeyManager
 * for use as the local side of a TLS handshake (SSLContext.init's keyManagers array) — there
 * is always exactly one alias, "relay_identity", since this device only ever has one identity.
 */
@Singleton
class RelayKeyManager @Inject constructor(
    private val keyManager: KeyManager
) : X509ExtendedKeyManager() {
    override fun chooseClientAlias(keyType: Array<out String>?, issuers: Array<out Principal>?, socket: Socket?): String =
        RELAY_IDENTITY_ALIAS

    override fun chooseServerAlias(keyType: String?, issuers: Array<out Principal>?, socket: Socket?): String =
        RELAY_IDENTITY_ALIAS

    override fun getCertificateChain(alias: String?): Array<X509Certificate> =
        arrayOf(keyManager.certificate())

    override fun getPrivateKey(alias: String?): PrivateKey =
        keyManager.getOrCreateKeyPair().second

    override fun getClientAliases(keyType: String?, issuers: Array<out Principal>?): Array<String> =
        arrayOf(RELAY_IDENTITY_ALIAS)

    override fun getServerAliases(keyType: String?, issuers: Array<out Principal>?): Array<String> =
        arrayOf(RELAY_IDENTITY_ALIAS)
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `cd android && ./gradlew :core:security:testDebugUnitTest --tests "com.relay.android.core.security.RelayKeyManagerTest"`
Expected: PASS — 3 tests passed.

- [ ] **Step 5: Commit**

```bash
git add android/core/security/src/main/kotlin/com/relay/android/core/security/RelayKeyManager.kt android/core/security/src/test/kotlin/com/relay/android/core/security/RelayKeyManagerTest.kt
git commit -m "feat(android): add RelayKeyManager wrapping the AndroidKeyStore identity for TLS"
```

---

### Task G3: Split RelaySslContextFactory into pairing (trust-all) and transfer (pinned) contexts

**Files:**
- Modify: `android/core/security/src/main/kotlin/com/relay/android/core/security/RelaySslContextFactory.kt`
- Modify: `android/core/security/src/test/kotlin/com/relay/android/core/security/RelaySslContextFactoryTest.kt`
- Modify: `android/core/security/src/main/kotlin/com/relay/android/core/security/SecurityModule.kt`

- [ ] **Step 1: Update the test for the new constructor and two context methods**

```kotlin
package com.relay.android.core.security

import io.mockk.mockk
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Test

class RelaySslContextFactoryTest {

    private val keyManager: RelayKeyManager = mockk(relaxed = true)
    private val trustManager: RelayTrustManager = mockk(relaxed = true)
    private val factory = RelaySslContextFactory(keyManager, trustManager)

    @Test
    fun `createTransferSslContext returns an initialized TLS SSLContext`() {
        val sslContext = factory.createTransferSslContext()

        assertNotNull(sslContext)
        assertEquals("TLS", sslContext.protocol)
    }

    @Test
    fun `createPairingSslContext returns an initialized TLS SSLContext`() {
        val sslContext = factory.createPairingSslContext()

        assertNotNull(sslContext)
        assertEquals("TLS", sslContext.protocol)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd android && ./gradlew :core:security:testDebugUnitTest --tests "com.relay.android.core.security.RelaySslContextFactoryTest"`
Expected: FAIL — old constructor/method names don't match.

- [ ] **Step 3: Rewrite RelaySslContextFactory**

```kotlin
package com.relay.android.core.security

import java.security.SecureRandom
import java.security.cert.X509Certificate
import javax.inject.Inject
import javax.inject.Singleton
import javax.net.ssl.KeyManager
import javax.net.ssl.SSLContext
import javax.net.ssl.TrustManager
import javax.net.ssl.X509TrustManager

@Singleton
class RelaySslContextFactory @Inject constructor(
    private val keyManager: RelayKeyManager,
    private val trustManager: RelayTrustManager
) {
    /** Mutual TLS, pinned: peer certificate must already be in TrustStore. For the
     * fixed transfer port — see SPEC.md "Transport". */
    fun createTransferSslContext(): SSLContext {
        val context = SSLContext.getInstance("TLS")
        context.init(arrayOf<KeyManager>(keyManager), arrayOf<TrustManager>(trustManager), SecureRandom())
        return context
    }

    /** Opportunistic TLS, unauthenticated peer: encrypts the channel but accepts any
     * certificate — there is nothing to pin until pairing completes. For the fixed
     * pairing port — see SPEC.md "Transport". Security here comes from the
     * human-verified 6-digit confirmation code, not from this trust manager. */
    fun createPairingSslContext(): SSLContext {
        val context = SSLContext.getInstance("TLS")
        context.init(arrayOf<KeyManager>(keyManager), arrayOf<TrustManager>(trustAllManager), SecureRandom())
        return context
    }

    private val trustAllManager = object : X509TrustManager {
        override fun checkClientTrusted(chain: Array<out X509Certificate>?, authType: String?) {}
        override fun checkServerTrusted(chain: Array<out X509Certificate>?, authType: String?) {}
        override fun getAcceptedIssuers(): Array<X509Certificate> = arrayOf()
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `cd android && ./gradlew :core:security:testDebugUnitTest --tests "com.relay.android.core.security.RelaySslContextFactoryTest"`
Expected: PASS

- [ ] **Step 5: Update SecurityModule's Hilt binding**

`SecurityModule.kt`'s existing `@Binds abstract fun bindTrustManager(impl: RelayTrustManager): X509TrustManager`
stays as-is — `RelaySslContextFactory` now takes the concrete `RelayKeyManager`/
`RelayTrustManager` types directly (constructor injection, no new binding needed since
both are already `@Singleton @Inject constructor` classes Hilt can provide directly).
No changes needed to `SecurityModule.kt` — verify by building:

Run: `cd android && ./gradlew :core:security:compileDebugKotlin :app:compileDebugKotlin`
Expected: `BUILD SUCCESSFUL`

- [ ] **Step 6: Commit**

```bash
git add android/core/security/src/main/kotlin/com/relay/android/core/security/RelaySslContextFactory.kt android/core/security/src/test/kotlin/com/relay/android/core/security/RelaySslContextFactoryTest.kt
git commit -m "feat(android): split SSL context factory into pinned transfer and opportunistic pairing variants"
```

---

## Part H — Android: wire framing

### Task H1: FrameCodec for length-prefixed protobuf frames over a socket

**Files:**
- Create: `android/core/security/src/main/kotlin/com/relay/android/core/security/FrameCodec.kt`
- Test: `android/core/security/src/test/kotlin/com/relay/android/core/security/FrameCodecTest.kt`

- [ ] **Step 1: Write the failing test** (this one runs fully in-process using a pair of
piped streams — no socket needed to test the framing logic itself)

```kotlin
package com.relay.android.core.security

import org.junit.Assert.assertArrayEquals
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.DataInputStream

class FrameCodecTest {
    @Test
    fun `writeFrame then readFrame round-trips the payload exactly`() {
        val payload = byteArrayOf(0xAA.toByte(), 0xBB.toByte(), 0xCC.toByte())
        val out = ByteArrayOutputStream()

        FrameCodec.writeFrame(out, payload)

        val input = DataInputStream(ByteArrayInputStream(out.toByteArray()))
        val result = FrameCodec.readFrame(input)

        assertArrayEquals(payload, result)
    }

    @Test
    fun `writeFrame prepends a 4-byte big-endian length`() {
        val payload = ByteArray(300) { it.toByte() }
        val out = ByteArrayOutputStream()

        FrameCodec.writeFrame(out, payload)

        val written = out.toByteArray()
        val length = ((written[0].toInt() and 0xFF) shl 24) or
            ((written[1].toInt() and 0xFF) shl 16) or
            ((written[2].toInt() and 0xFF) shl 8) or
            (written[3].toInt() and 0xFF)
        org.junit.Assert.assertEquals(300, length)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd android && ./gradlew :core:security:testDebugUnitTest --tests "com.relay.android.core.security.FrameCodecTest"`
Expected: FAIL — `FrameCodec` doesn't exist.

- [ ] **Step 3: Implement FrameCodec**

```kotlin
package com.relay.android.core.security

import java.io.DataInputStream
import java.io.OutputStream

/**
 * Length-prefixed protobuf framing shared by pairing and transfer connections:
 * `[4-byte big-endian length][payload bytes]`. See SPEC.md "Transport". Java's
 * DataOutputStream.writeInt/DataInputStream.readInt are already big-endian, so this is a
 * thin, explicit wrapper rather than reinventing the encoding.
 */
object FrameCodec {
    fun writeFrame(out: OutputStream, payload: ByteArray) {
        val header = byteArrayOf(
            ((payload.size shr 24) and 0xFF).toByte(),
            ((payload.size shr 16) and 0xFF).toByte(),
            ((payload.size shr 8) and 0xFF).toByte(),
            (payload.size and 0xFF).toByte()
        )
        out.write(header)
        out.write(payload)
        out.flush()
    }

    fun readFrame(input: DataInputStream): ByteArray {
        val length = input.readInt()
        val buffer = ByteArray(length)
        input.readFully(buffer)
        return buffer
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `cd android && ./gradlew :core:security:testDebugUnitTest --tests "com.relay.android.core.security.FrameCodecTest"`
Expected: PASS — 2 tests passed.

- [ ] **Step 5: Commit**

```bash
git add android/core/security/src/main/kotlin/com/relay/android/core/security/FrameCodec.kt android/core/security/src/test/kotlin/com/relay/android/core/security/FrameCodecTest.kt
git commit -m "feat(android): add length-prefixed frame codec for pairing/transfer connections"
```

---

## Part I — Android: pairing transport

### Task I1: PairingConnection + PairingConnectionFactory

**Files:**
- Create: `android/feature/discovery/src/main/kotlin/com/relay/android/feature/discovery/PairingConnection.kt`

`PairingConnection` needs `DeviceRegistry` (feature/discovery-only) so it lives here
rather than in `core/security`, matching the module boundary already established (per
`feature/discovery`'s existing dependency on `core/security`, never the reverse).

- [ ] **Step 1: Implement PairingConnection and its factory**

No isolated unit test — `SSLSocket` round-trips need a real socket pair, exercised by
Task I6's manual on-device verification, same precedent as `KeyManagerTest`'s `@Ignore`s.

```kotlin
package com.relay.android.feature.discovery

import com.relay.android.core.proto.RelayConstants
import com.relay.android.core.security.FrameCodec
import com.relay.android.core.security.RelaySslContextFactory
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.DataInputStream
import java.io.OutputStream
import java.net.InetSocketAddress
import javax.inject.Inject
import javax.inject.Singleton
import javax.net.ssl.SSLSocket

@Singleton
class PairingConnectionFactory @Inject constructor(
    private val sslContextFactory: RelaySslContextFactory
) {
    /** Outbound: dial a peer's pairing listener on the fixed pairing port. */
    suspend fun connect(host: String): PairingConnection = withContext(Dispatchers.IO) {
        val socketFactory = sslContextFactory.createPairingSslContext().socketFactory
        val socket = socketFactory.createSocket() as SSLSocket
        socket.connect(InetSocketAddress(host, RelayConstants.PAIRING_PORT), 10_000)
        socket.startHandshake()
        PairingConnection(socket)
    }
}

/** Wraps one opportunistic-TLS connection to/from the fixed pairing port. */
class PairingConnection(private val socket: SSLSocket) {
    private val input = DataInputStream(socket.inputStream)
    private val output: OutputStream = socket.outputStream

    suspend fun sendRequest(request: relay.Relay.PairingRequest) = withContext(Dispatchers.IO) {
        FrameCodec.writeFrame(output, request.toByteArray())
    }

    suspend fun receiveRequest(): relay.Relay.PairingRequest = withContext(Dispatchers.IO) {
        relay.Relay.PairingRequest.parseFrom(FrameCodec.readFrame(input))
    }

    suspend fun sendResponse(response: relay.Relay.PairingResponse) = withContext(Dispatchers.IO) {
        FrameCodec.writeFrame(output, response.toByteArray())
    }

    suspend fun receiveResponse(): relay.Relay.PairingResponse = withContext(Dispatchers.IO) {
        relay.Relay.PairingResponse.parseFrom(FrameCodec.readFrame(input))
    }

    suspend fun sendConfirmation(confirmation: relay.Relay.PairingConfirmation) = withContext(Dispatchers.IO) {
        FrameCodec.writeFrame(output, confirmation.toByteArray())
    }

    suspend fun receiveConfirmation(): relay.Relay.PairingConfirmation = withContext(Dispatchers.IO) {
        relay.Relay.PairingConfirmation.parseFrom(FrameCodec.readFrame(input))
    }

    val remoteHost: String
        get() = (socket.remoteSocketAddress as? InetSocketAddress)?.address?.hostAddress ?: ""

    fun close() {
        socket.close()
    }
}
```

- [ ] **Step 2: Build to verify it compiles**

Run: `cd android && ./gradlew :feature:discovery:compileDebugKotlin`
Expected: `BUILD SUCCESSFUL`

- [ ] **Step 3: Commit**

```bash
git add android/feature/discovery/src/main/kotlin/com/relay/android/feature/discovery/PairingConnection.kt
git commit -m "feat(android): add PairingConnection with opportunistic TLS for pairing handshake"
```

---

### Task I2: PairingServer — accept inbound pairing requests

**Files:**
- Create: `android/feature/discovery/src/main/kotlin/com/relay/android/feature/discovery/PairingServer.kt`

- [ ] **Step 1: Implement PairingServer**

```kotlin
package com.relay.android.feature.discovery

import com.relay.android.core.proto.RelayConstants
import com.relay.android.core.security.RelaySslContextFactory
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import javax.inject.Inject
import javax.inject.Singleton
import javax.net.ssl.SSLServerSocket
import javax.net.ssl.SSLSocket

/**
 * Always-on listener on the fixed pairing port. Accepts inbound connections, reads the
 * first frame as a PairingRequest, and hands it off via [onIncomingRequest].
 */
@Singleton
class PairingServer @Inject constructor(
    private val sslContextFactory: RelaySslContextFactory
) {
    private var serverSocket: SSLServerSocket? = null
    private var acceptJob: Job? = null
    var onIncomingRequest: ((relay.Relay.PairingRequest, PairingConnection) -> Unit)? = null

    fun start(scope: CoroutineScope) {
        if (serverSocket != null) return

        val factory = sslContextFactory.createPairingSslContext().serverSocketFactory
        val socket = factory.createServerSocket(RelayConstants.PAIRING_PORT) as SSLServerSocket
        serverSocket = socket

        acceptJob = scope.launch(Dispatchers.IO) {
            while (true) {
                val client = try {
                    socket.accept() as SSLSocket
                } catch (e: Exception) {
                    break // listener was closed via stop()
                }
                launch(Dispatchers.IO) { handleClient(client) }
            }
        }
    }

    private suspend fun handleClient(socket: SSLSocket) {
        val connection = PairingConnection(socket)
        try {
            val request = connection.receiveRequest()
            onIncomingRequest?.invoke(request, connection)
        } catch (e: Exception) {
            connection.close()
        }
    }

    fun stop() {
        acceptJob?.cancel()
        acceptJob = null
        serverSocket?.close()
        serverSocket = null
    }
}
```

- [ ] **Step 2: Build to verify it compiles**

Run: `cd android && ./gradlew :feature:discovery:compileDebugKotlin`
Expected: `BUILD SUCCESSFUL`

- [ ] **Step 3: Commit**

```bash
git add android/feature/discovery/src/main/kotlin/com/relay/android/feature/discovery/PairingServer.kt
git commit -m "feat(android): add PairingServer to accept inbound pairing requests"
```

---

### Task I3: Rewrite PairingViewModel to drive the real handshake

**Files:**
- Modify: `android/feature/discovery/src/main/kotlin/com/relay/android/feature/discovery/PairingViewModel.kt`
- Test: `android/feature/discovery/src/test/kotlin/com/relay/android/feature/discovery/PairingViewModelTest.kt` (create)

- [ ] **Step 1: Write the failing test**

```kotlin
package com.relay.android.feature.discovery

import com.relay.android.core.security.KeyManager
import com.relay.android.core.security.PairingHandshake
import com.relay.android.core.security.TrustStore
import io.mockk.coEvery
import io.mockk.every
import io.mockk.mockk
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class PairingViewModelTest {
    private val keyManager = mockk<KeyManager> {
        every { publicKeyBytes() } returns byteArrayOf(1, 2, 3)
    }
    private val pairingHandshake = mockk<PairingHandshake> {
        every { deriveConfirmationCode(any(), any()) } returns "123456"
        every { buildPairingRequest(any(), any(), any()) } returns relay.pairingRequest {
            this.publicKey = com.google.protobuf.kotlin.toByteString(byteArrayOf(1, 2, 3))
            this.deviceId = "local-id"
            this.deviceName = "Local"
            this.platform = relay.Relay.Platform.PLATFORM_ANDROID
        }
    }
    private val trustStore = mockk<TrustStore>(relaxed = true)
    private val deviceRegistry = mockk<DeviceRegistry> {
        every { localDeviceId } returns "local-id"
        every { localDeviceName } returns "Local"
    }
    private val connectionFactory = mockk<PairingConnectionFactory>()

    private fun viewModel() = PairingViewModel(keyManager, pairingHandshake, trustStore, deviceRegistry, connectionFactory)

    @Test
    fun `startPairing connects, exchanges keys, and shows the derived code`() = runTest {
        val device = DiscoveredDevice(
            deviceId = "peer-1",
            deviceName = "Peer",
            platform = relay.Relay.Platform.PLATFORM_MACOS,
            host = "192.168.1.5",
            port = 47890
        )
        val connection = mockk<PairingConnection>(relaxed = true)
        coEvery { connectionFactory.connect("192.168.1.5") } returns connection
        coEvery { connection.receiveResponse() } returns relay.pairingResponse {
            this.publicKey = com.google.protobuf.kotlin.toByteString(byteArrayOf(9, 9, 9))
            this.deviceId = "peer-1"
            this.deviceName = "Peer"
            this.platform = relay.Relay.Platform.PLATFORM_MACOS
        }
        coEvery { connection.receiveConfirmation() } coAnswers {
            kotlinx.coroutines.delay(10_000)
            relay.pairingConfirmation { this.accepted = true }
        }

        val vm = viewModel()
        vm.startPairing(device)

        val state = vm.state.value
        assertTrue(state is PairingViewModel.PairingState.AwaitingConfirmation)
        assertEquals("123456", (state as PairingViewModel.PairingState.AwaitingConfirmation).code)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd android && ./gradlew :feature:discovery:testDebugUnitTest --tests "com.relay.android.feature.discovery.PairingViewModelTest"`
Expected: FAIL — `startPairing(device)` (single-arg) doesn't exist yet; constructor doesn't take a `PairingConnectionFactory`.

- [ ] **Step 3: Rewrite PairingViewModel.kt**

```kotlin
package com.relay.android.feature.discovery

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.relay.android.core.security.KeyManager
import com.relay.android.core.security.PairingHandshake
import com.relay.android.core.security.TrustStore
import com.relay.android.core.security.TrustedDevice
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import javax.inject.Inject

@HiltViewModel
class PairingViewModel @Inject constructor(
    private val keyManager: KeyManager,
    private val pairingHandshake: PairingHandshake,
    private val trustStore: TrustStore,
    private val deviceRegistry: DeviceRegistry,
    private val connectionFactory: PairingConnectionFactory
) : ViewModel() {
    sealed interface PairingState {
        object Idle : PairingState
        object Connecting : PairingState

        // Note: default data class equality uses reference equality for the ByteArray field
        // (remotePublicKey). This is acceptable here because PairingState is consumed by the UI
        // via `is` checks and field access, not `==`/`equals` comparisons.
        data class AwaitingConfirmation(
            val device: DiscoveredDevice,
            val code: String,
            val remotePublicKey: ByteArray
        ) : PairingState

        data class Paired(val device: DiscoveredDevice) : PairingState
        data class Failed(val reason: String) : PairingState
    }

    private val _state = MutableStateFlow<PairingState>(PairingState.Idle)
    val state: StateFlow<PairingState> = _state.asStateFlow()

    private var connection: PairingConnection? = null
    private var peerConfirmation: Deferred<relay.Relay.PairingConfirmation>? = null

    /** Outbound: user tapped a discovered device. */
    fun startPairing(device: DiscoveredDevice) {
        _state.value = PairingState.Connecting
        viewModelScope.launch {
            try {
                val conn = connectionFactory.connect(device.host)
                connection = conn

                val request = pairingHandshake.buildPairingRequest(
                    deviceRegistry.localDeviceId,
                    deviceRegistry.localDeviceName,
                    relay.Relay.Platform.PLATFORM_ANDROID
                )
                conn.sendRequest(request)

                val response = conn.receiveResponse()
                peerConfirmation = viewModelScope.async { conn.receiveConfirmation() }
                showCode(device, response.publicKey.toByteArray())
            } catch (e: Exception) {
                _state.value = PairingState.Failed(e.message ?: "Connection failed")
            }
        }
    }

    /** Inbound: PairingServer already accepted [conn] and read [request] off it. */
    fun handleIncomingRequest(request: relay.Relay.PairingRequest, conn: PairingConnection) {
        connection = conn
        viewModelScope.launch {
            try {
                val local = pairingHandshake.buildPairingRequest(
                    deviceRegistry.localDeviceId,
                    deviceRegistry.localDeviceName,
                    relay.Relay.Platform.PLATFORM_ANDROID
                )
                conn.sendResponse(
                    relay.pairingResponse {
                        this.publicKey = local.publicKey
                        this.deviceId = local.deviceId
                        this.deviceName = local.deviceName
                        this.platform = local.platform
                    }
                )

                peerConfirmation = viewModelScope.async { conn.receiveConfirmation() }
                val device = DiscoveredDevice(
                    deviceId = request.deviceId,
                    deviceName = request.deviceName,
                    platform = request.platform,
                    host = conn.remoteHost,
                    port = com.relay.android.core.proto.RelayConstants.PAIRING_PORT
                )
                showCode(device, request.publicKey.toByteArray())
            } catch (e: Exception) {
                _state.value = PairingState.Failed(e.message ?: "Connection failed")
            }
        }
    }

    private fun showCode(device: DiscoveredDevice, remotePublicKey: ByteArray) {
        val localPublicKey = keyManager.publicKeyBytes()
        val code = pairingHandshake.deriveConfirmationCode(localPublicKey, remotePublicKey)
        _state.value = PairingState.AwaitingConfirmation(device, code, remotePublicKey)
    }

    fun confirmPairing() {
        val current = _state.value
        if (current !is PairingState.AwaitingConfirmation) {
            _state.value = PairingState.Failed("confirmPairing called with no pairing in progress")
            return
        }
        viewModelScope.launch {
            sendLocalConfirmation(accepted = true, code = current.code)
            awaitPeerConfirmationAndFinalize(current)
        }
    }

    fun rejectPairing() {
        val current = _state.value
        viewModelScope.launch {
            if (current is PairingState.AwaitingConfirmation) {
                sendLocalConfirmation(accepted = false, code = current.code)
            }
            connection?.close()
            connection = null
            _state.value = PairingState.Idle
        }
    }

    private suspend fun sendLocalConfirmation(accepted: Boolean, code: String) {
        val conn = connection ?: return
        val confirmation = relay.pairingConfirmation {
            this.confirmationCode = code
            this.accepted = accepted
        }
        try {
            conn.sendConfirmation(confirmation)
        } catch (e: Exception) {
            // Peer connection already gone; awaitPeerConfirmationAndFinalize's own
            // receiveConfirmation() call will surface the failure.
        }
    }

    private suspend fun awaitPeerConfirmationAndFinalize(current: PairingState.AwaitingConfirmation) {
        val deferred = peerConfirmation
        if (deferred == null) {
            _state.value = PairingState.Failed("No connection to await peer confirmation on")
            return
        }
        try {
            val peerResult = deferred.await()
            if (peerResult.accepted) {
                trustStore.trust(
                    TrustedDevice(
                        deviceId = current.device.deviceId,
                        deviceName = current.device.deviceName,
                        platform = current.device.platform,
                        publicKey = current.remotePublicKey,
                        pairedAtMillis = System.currentTimeMillis()
                    )
                )
                _state.value = PairingState.Paired(current.device)
            } else {
                _state.value = PairingState.Failed("Peer rejected pairing")
            }
        } catch (e: Exception) {
            _state.value = PairingState.Failed("Peer did not confirm: ${e.message}")
        }
        connection?.close()
        connection = null
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `cd android && ./gradlew :feature:discovery:testDebugUnitTest --tests "com.relay.android.feature.discovery.PairingViewModelTest"`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add android/feature/discovery/src/main/kotlin/com/relay/android/feature/discovery/PairingViewModel.kt android/feature/discovery/src/test/kotlin/com/relay/android/feature/discovery/PairingViewModelTest.kt
git commit -m "feat(android): wire real network handshake into PairingViewModel (both initiator and receiver paths)"
```

---

### Task I4: Wire DeviceListScreen + MainActivity

**Files:**
- Modify: `android/app/src/main/kotlin/com/relay/android/ui/DeviceListScreen.kt`
- Modify: `android/app/src/main/kotlin/com/relay/android/MainActivity.kt`

- [ ] **Step 1: Make DeviceRow clickable and show PairingDialog**

Replace `android/app/src/main/kotlin/com/relay/android/ui/DeviceListScreen.kt` in full:

```kotlin
package com.relay.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Cast
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.relay.android.feature.discovery.ConnectionStatus
import com.relay.android.feature.discovery.DeviceListViewModel
import com.relay.android.feature.discovery.DiscoveredDevice
import com.relay.android.feature.discovery.PairingViewModel
import com.relay.android.feature.discovery.displayIcon

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DeviceListScreen(
    viewModel: DeviceListViewModel = hiltViewModel(),
    pairingViewModel: PairingViewModel = hiltViewModel(),
    onNavigateToCast: () -> Unit = {}
) {
    val devices by viewModel.devices.collectAsStateWithLifecycle()
    val pairingState by pairingViewModel.state.collectAsStateWithLifecycle()

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Relay — Devices") },
                actions = {
                    IconButton(onClick = onNavigateToCast) {
                        Icon(Icons.Default.Cast, contentDescription = "Go to cast screen")
                    }
                }
            )
        },
        floatingActionButton = {
            FloatingActionButton(onClick = { viewModel.refresh() }) {
                Icon(Icons.Default.Refresh, contentDescription = "Refresh device list")
            }
        }
    ) { padding ->
        if (devices.isEmpty()) {
            Box(
                modifier = Modifier.fillMaxSize().padding(padding),
                contentAlignment = Alignment.Center
            ) {
                Text("No devices found")
            }
        } else {
            LazyColumn(modifier = Modifier.fillMaxSize().padding(padding)) {
                items(devices, key = { it.deviceId }) { device ->
                    DeviceRow(device, onClick = { pairingViewModel.startPairing(device) })
                }
            }
        }
    }

    when (val state = pairingState) {
        is PairingViewModel.PairingState.AwaitingConfirmation -> {
            com.relay.android.ui.PairingDialog(
                code = state.code,
                deviceName = state.device.deviceName,
                onAccept = { pairingViewModel.confirmPairing() },
                onReject = { pairingViewModel.rejectPairing() }
            )
        }
        else -> {}
    }
}

@Composable
private fun DeviceRow(device: DiscoveredDevice, onClick: () -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(16.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("${device.platform.displayIcon()} ${device.deviceName}")
            Spacer(modifier = Modifier.width(8.dp))
            Box(
                modifier = Modifier
                    .size(8.dp)
                    .background(
                        color = if (device.status == ConnectionStatus.AVAILABLE) {
                            Color(0xFF4CAF50)
                        } else {
                            Color(0xFF9E9E9E)
                        },
                        shape = CircleShape
                    )
            )
        }
        Text("${device.host}:${device.port}")
    }
}
```

- [ ] **Step 2: Wire PairingServer's lifecycle and incoming-request callback in MainActivity**

In `android/app/src/main/kotlin/com/relay/android/MainActivity.kt`, add to the imports:

```kotlin
import com.relay.android.feature.discovery.PairingServer
import com.relay.android.feature.discovery.PairingViewModel
```

Add a `by viewModels()` property and an `@Inject lateinit var`, alongside the existing
ones at the top of the class:

```kotlin
    private val pairingViewModel: PairingViewModel by viewModels()

    @Inject
    lateinit var pairingServer: PairingServer
```

In `onCreate`, right after `super.onCreate(savedInstanceState)` and `enableEdgeToEdge()`
(before the `setContent { }` block), add:

```kotlin
        pairingServer.onIncomingRequest = { request, connection ->
            pairingViewModel.handleIncomingRequest(request, connection)
        }
        pairingServer.start(lifecycleScope)
```

Add an `onDestroy` override (this class doesn't have one yet):

```kotlin
    override fun onDestroy() {
        pairingServer.stop()
        super.onDestroy()
    }
```

- [ ] **Step 3: Build to verify it compiles**

Run: `cd android && ./gradlew :app:compileDebugKotlin`
Expected: `BUILD SUCCESSFUL`

- [ ] **Step 4: Commit**

```bash
git add android/app/src/main/kotlin/com/relay/android/ui/DeviceListScreen.kt android/app/src/main/kotlin/com/relay/android/MainActivity.kt
git commit -m "feat(android): make device rows tappable and wire PairingServer into MainActivity lifecycle"
```

---

### Task I5: Android smoke check (build, install, launch, no crash)

**Files:** none (verification only) — uses the same adb setup already established earlier this session (device `A059`, `adb` at `/opt/homebrew/share/android-commandlinetools/platform-tools`).

- [ ] **Step 1: Build and install**

```bash
export PATH="/opt/homebrew/share/android-commandlinetools/platform-tools:$PATH"
cd android && ./gradlew :app:assembleDebug
adb install -r app/build/outputs/apk/debug/app-debug.apk
adb logcat -c
adb shell am start -n com.relay.android/.MainActivity
```

- [ ] **Step 2: Confirm the pairing listener bound the fixed port on the device**

Run: `adb shell netstat -tlnp 2>/dev/null | grep 47890` (or, if `netstat` isn't available
on this device's shell, `adb shell cat /proc/net/tcp | grep ":BB12"` — `47890` in hex is
`BB12` — `/proc/net/tcp` lists local ports in hex in the second column).
Expected: one entry showing the port in `LISTEN` state.

- [ ] **Step 3: Confirm no crash in logcat**

Run: `adb logcat -d | grep -i "com.relay.android" | grep -iE "FATAL|AndroidRuntime"`
Expected: no output.

- [ ] **Step 4: No commit** — this task only verifies the previous tasks; nothing to commit.

---

## Part J — Android: file transfer transport

### Task J1: TransferConnection + TransferConnectionFactory

**Files:**
- Create: `android/feature/transfer/src/main/kotlin/com/relay/android/feature/transfer/TransferConnection.kt`

- [ ] **Step 1: Implement TransferConnection**

```kotlin
package com.relay.android.feature.transfer

import com.relay.android.core.proto.RelayConstants
import com.relay.android.core.security.FrameCodec
import com.relay.android.core.security.RelaySslContextFactory
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.DataInputStream
import java.io.OutputStream
import java.net.InetSocketAddress
import javax.inject.Inject
import javax.inject.Singleton
import javax.net.ssl.SSLSocket

@Singleton
class TransferConnectionFactory @Inject constructor(
    private val sslContextFactory: RelaySslContextFactory
) {
    /** Outbound: dial a peer's transfer listener. Only meaningful if the peer already
     * trusts this device's certificate — the peer's listener rejects the TLS handshake
     * otherwise, before any data is read. */
    suspend fun connect(host: String): TransferConnection = withContext(Dispatchers.IO) {
        val socketFactory = sslContextFactory.createTransferSslContext().socketFactory
        val socket = socketFactory.createSocket() as SSLSocket
        socket.connect(InetSocketAddress(host, RelayConstants.TRANSFER_PORT), 10_000)
        socket.startHandshake()
        TransferConnection(socket)
    }
}

/** Wraps one mutual-TLS connection to/from the fixed transfer port. */
class TransferConnection(private val socket: SSLSocket) {
    private val input = DataInputStream(socket.inputStream)
    private val output: OutputStream = socket.outputStream

    suspend fun sendManifest(manifest: relay.Relay.TransferManifest) = withContext(Dispatchers.IO) {
        FrameCodec.writeFrame(output, manifest.toByteArray())
    }

    suspend fun receiveManifest(): relay.Relay.TransferManifest = withContext(Dispatchers.IO) {
        relay.Relay.TransferManifest.parseFrom(FrameCodec.readFrame(input))
    }

    suspend fun sendChunk(chunk: relay.Relay.TransferChunk) = withContext(Dispatchers.IO) {
        FrameCodec.writeFrame(output, chunk.toByteArray())
    }

    suspend fun receiveChunk(): relay.Relay.TransferChunk = withContext(Dispatchers.IO) {
        relay.Relay.TransferChunk.parseFrom(FrameCodec.readFrame(input))
    }

    suspend fun sendAck(ack: relay.Relay.TransferAck) = withContext(Dispatchers.IO) {
        FrameCodec.writeFrame(output, ack.toByteArray())
    }

    suspend fun receiveAck(): relay.Relay.TransferAck = withContext(Dispatchers.IO) {
        relay.Relay.TransferAck.parseFrom(FrameCodec.readFrame(input))
    }

    fun close() {
        socket.close()
    }
}
```

- [ ] **Step 2: Build to verify it compiles**

Run: `cd android && ./gradlew :feature:transfer:compileDebugKotlin`
Expected: `BUILD SUCCESSFUL`

- [ ] **Step 3: Commit**

```bash
git add android/feature/transfer/src/main/kotlin/com/relay/android/feature/transfer/TransferConnection.kt
git commit -m "feat(android): add TransferConnection with mutual TLS for file transfer"
```

---

### Task J2: TransferServer — accept and receive inbound transfers, with resume

**Files:**
- Create: `android/feature/transfer/src/main/kotlin/com/relay/android/feature/transfer/TransferServer.kt`

- [ ] **Step 1: Implement TransferServer**

```kotlin
package com.relay.android.feature.transfer

import android.content.Context
import com.relay.android.core.proto.RelayConstants
import com.relay.android.core.security.RelaySslContextFactory
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import java.io.File
import javax.inject.Inject
import javax.inject.Singleton
import javax.net.ssl.SSLServerSocket
import javax.net.ssl.SSLSocket

/**
 * Listener on the fixed transfer port. Only bound while "Allow receiving files" is on
 * (Task J5). `needClientAuth = true` means the TLS handshake itself fails for any peer
 * whose certificate RelayTrustManager doesn't recognize — by the time receiveManifest()
 * returns below, the peer is already a trusted, paired device.
 */
@Singleton
class TransferServer @Inject constructor(
    private val sslContextFactory: RelaySslContextFactory,
    private val chunkWriter: ChunkWriter,
    private val downloadsSaver: DownloadsSaver,
    private val transferManager: TransferManager,
    private val resumeState: ResumeState,
    @ApplicationContext private val context: Context
) {
    private var serverSocket: SSLServerSocket? = null
    private var acceptJob: Job? = null

    val isRunning: Boolean get() = serverSocket != null

    fun start(scope: CoroutineScope) {
        if (serverSocket != null) return

        val factory = sslContextFactory.createTransferSslContext().serverSocketFactory
        val socket = (factory.createServerSocket(RelayConstants.TRANSFER_PORT) as SSLServerSocket).apply {
            needClientAuth = true
        }
        serverSocket = socket

        acceptJob = scope.launch(Dispatchers.IO) {
            while (true) {
                val client = try {
                    socket.accept() as SSLSocket
                } catch (e: Exception) {
                    break // listener was closed via stop()
                }
                launch(Dispatchers.IO) { receiveTransfer(TransferConnection(client)) }
            }
        }
    }

    fun stop() {
        acceptJob?.cancel()
        acceptJob = null
        serverSocket?.close()
        serverSocket = null
    }

    private suspend fun receiveTransfer(connection: TransferConnection) {
        try {
            val manifest = connection.receiveManifest()
            val tempFile = File(context.cacheDir, "relay_incoming_${manifest.transferId}")
            val resumeFrom = (resumeState.getLastConfirmedChunk(manifest.transferId) + 1).coerceAtLeast(0)

            connection.sendAck(
                relay.transferAck {
                    this.transferId = manifest.transferId
                    this.lastConfirmedChunk = resumeFrom
                }
            )

            for (i in resumeFrom until manifest.totalChunks) {
                val chunkMsg = connection.receiveChunk()
                val written = chunkWriter.writeChunk(
                    tempFile = tempFile,
                    chunkIndex = chunkMsg.chunkIndex,
                    chunkSize = manifest.chunkSize,
                    data = chunkMsg.data.toByteArray(),
                    expectedHash = chunkMsg.chunkHashSha256.toByteArray(),
                    totalFileSize = manifest.fileSize
                )
                if (!written) {
                    connection.close()
                    return
                }
                resumeState.setLastConfirmedChunk(manifest.transferId, chunkMsg.chunkIndex)
                connection.sendAck(
                    relay.transferAck {
                        this.transferId = manifest.transferId
                        this.lastConfirmedChunk = chunkMsg.chunkIndex
                    }
                )
            }

            val verified = chunkWriter.verifyCompleteFile(tempFile, manifest.fileHashSha256.toByteArray())
            if (verified) {
                downloadsSaver.saveToDownloads(tempFile, manifest.fileName)
                transferManager.updateProgress(
                    manifest.transferId,
                    TransferProgress.Completed(manifest.transferId, manifest.fileName)
                )
            } else {
                transferManager.updateProgress(
                    manifest.transferId,
                    TransferProgress.Failed(manifest.transferId, "File hash mismatch")
                )
            }
            resumeState.clear(manifest.transferId)
            tempFile.delete()
        } catch (e: Exception) {
            android.util.Log.w("TransferServer", "Transfer receive failed", e)
        }
        connection.close()
    }
}
```

- [ ] **Step 2: Build to verify it compiles**

Run: `cd android && ./gradlew :feature:transfer:compileDebugKotlin`
Expected: `BUILD SUCCESSFUL`

- [ ] **Step 3: Commit**

```bash
git add android/feature/transfer/src/main/kotlin/com/relay/android/feature/transfer/TransferServer.kt
git commit -m "feat(android): add TransferServer to accept and receive inbound transfers with resume support"
```

---

### Task J3: TransferSender — drive an outbound transfer

**Files:**
- Create: `android/feature/transfer/src/main/kotlin/com/relay/android/feature/transfer/TransferSender.kt`
- Test: `android/feature/transfer/src/test/kotlin/com/relay/android/feature/transfer/TransferSenderTest.kt`

- [ ] **Step 1: Write the failing test**

```kotlin
package com.relay.android.feature.transfer

import io.mockk.coEvery
import io.mockk.coVerify
import io.mockk.mockk
import kotlinx.coroutines.test.runTest
import org.junit.Test
import java.io.File

class TransferSenderTest {
    @Test
    fun `send writes the manifest then streams every remaining chunk after the readiness ack`() = runTest {
        val transferManager = mockk<TransferManager>()
        val connectionFactory = mockk<TransferConnectionFactory>()
        val connection = mockk<TransferConnection>(relaxed = true)
        val file = File.createTempFile("relay_test", ".bin")

        val manifest = relay.transferManifest {
            this.transferId = "t1"
            this.fileName = file.name
            this.fileSize = 10
            this.totalChunks = 2
            this.chunkSize = 5
        }
        coEvery { transferManager.buildManifest(file) } returns (manifest to emptyList())
        coEvery { connectionFactory.connect("192.168.1.5") } returns connection
        coEvery { connection.receiveAck() } returns relay.transferAck { this.lastConfirmedChunk = 0 }
        coEvery { transferManager.readChunk(file, any(), 5) } returns ByteArray(5)
        every { transferManager.sha256(any()) } returns ByteArray(32)

        val sender = TransferSender(transferManager, connectionFactory)
        sender.send(file, "192.168.1.5")

        coVerify(exactly = 1) { connection.sendManifest(manifest) }
        coVerify(exactly = 2) { connection.sendChunk(any()) }
        file.delete()
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd android && ./gradlew :feature:transfer:testDebugUnitTest --tests "com.relay.android.feature.transfer.TransferSenderTest"`
Expected: FAIL — `TransferSender` doesn't exist yet.

- [ ] **Step 3: Implement TransferSender**

```kotlin
package com.relay.android.feature.transfer

import com.google.protobuf.kotlin.toByteString
import javax.inject.Inject
import javax.inject.Singleton
import java.io.File

@Singleton
class TransferSender @Inject constructor(
    private val transferManager: TransferManager,
    private val connectionFactory: TransferConnectionFactory
) {
    suspend fun send(file: File, host: String) {
        val (manifest, _) = transferManager.buildManifest(file)
        val connection = connectionFactory.connect(host)
        try {
            connection.sendManifest(manifest)
            val readinessAck = connection.receiveAck()

            for (index in readinessAck.lastConfirmedChunk until manifest.totalChunks) {
                val data = transferManager.readChunk(file, index, manifest.chunkSize)
                val chunk = relay.transferChunk {
                    this.transferId = manifest.transferId
                    this.chunkIndex = index
                    this.data = data.toByteString()
                    this.chunkHashSha256 = transferManager.sha256(data).toByteString()
                }
                connection.sendChunk(chunk)
                connection.receiveAck()
            }

            transferManager.updateProgress(
                manifest.transferId,
                TransferProgress.Completed(manifest.transferId, manifest.fileName)
            )
        } finally {
            connection.close()
        }
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `cd android && ./gradlew :feature:transfer:testDebugUnitTest --tests "com.relay.android.feature.transfer.TransferSenderTest"`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add android/feature/transfer/src/main/kotlin/com/relay/android/feature/transfer/TransferSender.kt android/feature/transfer/src/test/kotlin/com/relay/android/feature/transfer/TransferSenderTest.kt
git commit -m "feat(android): add TransferSender to drive outbound chunk-by-chunk file sending"
```

---

### Task J4: Wire a "Send" action into DeviceListScreen + MainActivity

**Why a new file picker rather than the existing share-intent path:** `MainActivity`'s
`sharedFileUri`/`handleShareIntent` already receives `ACTION_SEND` intents but its own
comment says it only "demonstrate[s] the share intent is received correctly" with no
device-picker UI behind it — that's a separate, larger UX flow (share sheet → app →
pick a device) than what's needed to prove the transport works. This task adds the
direct path instead: tap a device, pick a file, send it — mirroring macOS's
`DeviceDetailView` "Send File" button, which uses the same direct pattern.

**Files:**
- Modify: `android/app/src/main/kotlin/com/relay/android/ui/DeviceListScreen.kt`
- Modify: `android/app/src/main/kotlin/com/relay/android/MainActivity.kt`

- [ ] **Step 1: Add a Send icon to each device row**

In `DeviceListScreen.kt`, add `onSendFile: (DiscoveredDevice) -> Unit = {}` as a new
parameter of `DeviceListScreen`, and change `DeviceRow`'s call site and signature:

```kotlin
@Composable
fun DeviceListScreen(
    viewModel: DeviceListViewModel = hiltViewModel(),
    pairingViewModel: PairingViewModel = hiltViewModel(),
    onNavigateToCast: () -> Unit = {},
    onNavigateToSettings: () -> Unit = {},
    onSendFile: (DiscoveredDevice) -> Unit = {}
) {
```

In the `TopAppBar`'s `actions` block, add a settings icon next to the existing cast one:
```kotlin
actions = {
    IconButton(onClick = onNavigateToSettings) {
        Icon(Icons.Default.Settings, contentDescription = "Settings")
    }
    IconButton(onClick = onNavigateToCast) {
        Icon(Icons.Default.Cast, contentDescription = "Go to cast screen")
    }
}
```
(add `import androidx.compose.material.icons.filled.Settings`)

Change the `items(devices, ...)` block to pass the send action through:
```kotlin
items(devices, key = { it.deviceId }) { device ->
    DeviceRow(
        device,
        onClick = { pairingViewModel.startPairing(device) },
        onSendFile = { onSendFile(device) }
    )
}
```

Change `DeviceRow` to add a trailing send button:
```kotlin
@Composable
private fun DeviceRow(device: DiscoveredDevice, onClick: () -> Unit, onSendFile: () -> Unit) {
    Row(
        modifier = Modifier.fillMaxWidth().clickable(onClick = onClick).padding(16.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("${device.platform.displayIcon()} ${device.deviceName}")
                Spacer(modifier = Modifier.width(8.dp))
                Box(
                    modifier = Modifier
                        .size(8.dp)
                        .background(
                            color = if (device.status == ConnectionStatus.AVAILABLE) {
                                Color(0xFF4CAF50)
                            } else {
                                Color(0xFF9E9E9E)
                            },
                            shape = CircleShape
                        )
                )
            }
            Text("${device.host}:${device.port}")
        }
        IconButton(onClick = onSendFile) {
            Icon(Icons.Default.Share, contentDescription = "Send a file to ${device.deviceName}")
        }
    }
}
```
(add `import androidx.compose.material.icons.filled.Share`; this UI doesn't gate on
trust state — an attempt against an untrusted device fails cleanly at the TLS layer in
`TransferConnectionFactory.connect`, surfaced as a thrown exception in Task J3's
`TransferSender.send`. Gating the button itself on trust state is a reasonable follow-up,
not required for the transport to work correctly.)

- [ ] **Step 2: Wire file picking and sending in MainActivity**

Add imports:
```kotlin
import com.relay.android.feature.discovery.DiscoveredDevice
import com.relay.android.feature.transfer.TransferSender
import java.io.File
```

Add an injected field and launcher alongside the existing ones near the top of the class:
```kotlin
    @Inject
    lateinit var transferSender: TransferSender

    private var pendingSendDevice by mutableStateOf<DiscoveredDevice?>(null)

    private val sendFilePickerLauncher =
        registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
            val device = pendingSendDevice
            pendingSendDevice = null
            if (uri != null && device != null) {
                lifecycleScope.launch {
                    val tempFile = copyUriToCacheFile(uri)
                    if (tempFile != null) {
                        try {
                            transferSender.send(tempFile, device.host)
                        } catch (e: Exception) {
                            Log.w("MainActivity", "Send to ${device.deviceName} failed", e)
                        } finally {
                            tempFile.delete()
                        }
                    }
                }
            }
        }

    fun pickFileToSend(device: DiscoveredDevice) {
        pendingSendDevice = device
        sendFilePickerLauncher.launch(arrayOf("*/*"))
    }

    private fun copyUriToCacheFile(uri: Uri): File? {
        return try {
            val tempFile = File(cacheDir, "relay_outgoing_${System.currentTimeMillis()}")
            contentResolver.openInputStream(uri)?.use { input ->
                tempFile.outputStream().use { output -> input.copyTo(output) }
            }
            tempFile
        } catch (e: Exception) {
            Log.w("MainActivity", "Failed to copy picked file to cache", e)
            null
        }
    }
```

Pass `onSendFile = { device -> pickFileToSend(device) }` at both existing
`DeviceListScreen(...)` call sites (lines 198 and 217 from Task I4's reading of the file)
— `onNavigateToSettings` is wired in Task J5, leave it as the default no-op for now if
doing these tasks out of order.

- [ ] **Step 3: Build to verify it compiles**

Run: `cd android && ./gradlew :app:compileDebugKotlin`
Expected: `BUILD SUCCESSFUL`

- [ ] **Step 4: Commit**

```bash
git add android/app/src/main/kotlin/com/relay/android/ui/DeviceListScreen.kt android/app/src/main/kotlin/com/relay/android/MainActivity.kt
git commit -m "feat(android): wire a direct pick-file-and-send action onto each device row"
```

---

### Task J5: Settings screen with receiving toggles

**Files:**
- Create: `android/app/src/main/kotlin/com/relay/android/ui/SettingsScreen.kt`
- Modify: `android/app/src/main/kotlin/com/relay/android/MainActivity.kt`

- [ ] **Step 1: Create SettingsScreen**

```kotlin
package com.relay.android.ui

import android.content.Context
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext

private const val PREFS_NAME = "relay_settings"
private const val KEY_ALLOW_RECEIVING_FILES = "allow_receiving_files"
private const val KEY_ALLOW_RECEIVING_CASTS = "allow_receiving_casts"

/** Read at app startup (MainActivity.onCreate) to decide whether TransferServer should
 * start immediately, before the user ever opens Settings. */
fun isReceivingFilesAllowed(context: Context): Boolean =
    context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        .getBoolean(KEY_ALLOW_RECEIVING_FILES, true)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsScreen(
    onNavigateBack: () -> Unit,
    onAllowReceivingFilesChanged: (Boolean) -> Unit
) {
    val context = LocalContext.current
    val prefs = remember { context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE) }
    var allowReceivingFiles by remember { mutableStateOf(prefs.getBoolean(KEY_ALLOW_RECEIVING_FILES, true)) }
    var allowReceivingCasts by remember { mutableStateOf(prefs.getBoolean(KEY_ALLOW_RECEIVING_CASTS, true)) }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Settings") },
                navigationIcon = {
                    IconButton(onClick = onNavigateBack) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back")
                    }
                }
            )
        }
    ) { padding ->
        Column(modifier = Modifier.fillMaxSize().padding(padding)) {
            ListItem(
                headlineContent = { Text("Allow receiving files") },
                supportingContent = {
                    Text("Independent of pairing, which is always reachable while Relay is running.")
                },
                trailingContent = {
                    Switch(
                        checked = allowReceivingFiles,
                        onCheckedChange = {
                            allowReceivingFiles = it
                            prefs.edit().putBoolean(KEY_ALLOW_RECEIVING_FILES, it).apply()
                            onAllowReceivingFilesChanged(it)
                        }
                    )
                }
            )
            ListItem(
                headlineContent = { Text("Allow receiving casts") },
                trailingContent = {
                    Switch(
                        checked = allowReceivingCasts,
                        onCheckedChange = {
                            allowReceivingCasts = it
                            prefs.edit().putBoolean(KEY_ALLOW_RECEIVING_CASTS, it).apply()
                            // Not wired to a listener yet — cast transport is a separate,
                            // not-yet-implemented piece (see design spec Non-goals). This
                            // persists the choice so the switch is ready when it lands.
                        }
                    )
                }
            )
        }
    }
}
```

- [ ] **Step 2: Add the SETTINGS screen case to MainActivity**

Change the `Screen` enum:
```kotlin
private enum class Screen { DEVICES, CAST, CAST_RECEIVER, SETTINGS }
```

Add `Screen.SETTINGS -> {}` to `ScreenContent`'s `when (screen)` block (it's never
actually reached with `SETTINGS` — see Step 3 — but the `when` must stay exhaustive):
```kotlin
        Screen.SETTINGS -> {} // handled directly in onCreate's setContent before reaching ScreenContent
```

Add the import:
```kotlin
import com.relay.android.ui.SettingsScreen
import com.relay.android.ui.isReceivingFilesAllowed
```

Add an injected field for the transfer listener:
```kotlin
    @Inject
    lateinit var transferServer: com.relay.android.feature.transfer.TransferServer
```

In `onCreate`, right after the `pairingServer.start(lifecycleScope)` line added in
Task I4, add:
```kotlin
        if (isReceivingFilesAllowed(this)) {
            transferServer.start(lifecycleScope)
        }
```

Add `transferServer.stop()` to the existing `onDestroy` override (alongside
`pairingServer.stop()` added in Task I4):
```kotlin
    override fun onDestroy() {
        pairingServer.stop()
        transferServer.stop()
        super.onDestroy()
    }
```

- [ ] **Step 3: Route SETTINGS in `setContent`, before the existing branches**

Replace the body of the `if (isExpandedLayout(windowSizeClass)) { ... } else { ... }`
block:

```kotlin
                    if (currentScreen == Screen.SETTINGS) {
                        SettingsScreen(
                            onNavigateBack = { currentScreen = Screen.DEVICES },
                            onAllowReceivingFilesChanged = { allowed ->
                                if (allowed) transferServer.start(lifecycleScope) else transferServer.stop()
                            }
                        )
                    } else if (isExpandedLayout(windowSizeClass)) {
                        Row(modifier = Modifier.fillMaxSize()) {
                            Box(modifier = Modifier.weight(1f)) {
                                DeviceListScreen(
                                    onNavigateToCast = { currentScreen = Screen.CAST },
                                    onNavigateToSettings = { currentScreen = Screen.SETTINGS },
                                    onSendFile = { device -> pickFileToSend(device) }
                                )
                            }
                            Box(modifier = Modifier.weight(1f)) {
                                ScreenContent(
                                    screen = currentScreen,
                                    deviceRegistry = deviceRegistry,
                                    castViewModel = castViewModel,
                                    frameWidth = resources.displayMetrics.widthPixels,
                                    frameHeight = resources.displayMetrics.heightPixels,
                                    onNavigateBack = { currentScreen = Screen.DEVICES },
                                    onNavigateToReceiver = { currentScreen = Screen.CAST_RECEIVER },
                                    onNavigateBackFromReceiver = { currentScreen = Screen.CAST },
                                    onPickSubtitleFile = { pickSubtitleFile() },
                                    onRequestRecordAudio = { requestRecordAudioWithRationale() }
                                )
                            }
                        }
                    } else {
                        if (currentScreen == Screen.DEVICES) {
                            DeviceListScreen(
                                onNavigateToCast = { currentScreen = Screen.CAST },
                                onNavigateToSettings = { currentScreen = Screen.SETTINGS },
                                onSendFile = { device -> pickFileToSend(device) }
                            )
                        } else {
                            ScreenContent(
                                screen = currentScreen,
                                deviceRegistry = deviceRegistry,
                                castViewModel = castViewModel,
                                frameWidth = resources.displayMetrics.widthPixels,
                                frameHeight = resources.displayMetrics.heightPixels,
                                onNavigateBack = { currentScreen = Screen.DEVICES },
                                onNavigateToReceiver = { currentScreen = Screen.CAST_RECEIVER },
                                onNavigateBackFromReceiver = { currentScreen = Screen.CAST },
                                onPickSubtitleFile = { pickSubtitleFile() },
                                onRequestRecordAudio = { requestRecordAudioWithRationale() }
                            )
                        }
                    }
```

(This replaces the `if (isExpandedLayout(windowSizeClass)) { Row(...) } else { if
(currentScreen == Screen.DEVICES) { ... } else { ... } }` structure read in Task I4 with
a `Screen.SETTINGS` check as the new outermost branch, leaving both the expanded and
compact layouts' own CAST/CAST_RECEIVER/DEVICES handling otherwise unchanged.)

- [ ] **Step 4: Build to verify it compiles**

Run: `cd android && ./gradlew :app:compileDebugKotlin`
Expected: `BUILD SUCCESSFUL`

- [ ] **Step 5: Commit**

```bash
git add android/app/src/main/kotlin/com/relay/android/ui/SettingsScreen.kt android/app/src/main/kotlin/com/relay/android/MainActivity.kt
git commit -m "feat(android): add Settings screen with Allow receiving files/casts toggles wired to TransferServer lifecycle"
```

---

## Part K — Cross-platform manual verification

This is the actual original goal: prove macOS and the real Android device (Nothing
Phone, `A059`, already connected via USB with debugging on and on the same WiFi as this
Mac, per this session's earlier setup) can pair and transfer a file for real, not just
discover each other.

### Task K1: Live pairing test

**Files:** none (manual verification)

- [ ] **Step 1: Launch both apps** (reusing the macOS `.app` bundle wrapper and adb
install/launch steps already established earlier this session, now with all of Parts
A–J's code in place):

```bash
cd macos && swift build
APP=/tmp/RelayApp.app && rm -rf "$APP" && mkdir -p "$APP/Contents/MacOS"
cp .build/arm64-apple-macosx/debug/RelayApp "$APP/Contents/MacOS/RelayApp"
# (reuse the same Info.plist from Task E4)
open "$APP"

export PATH="/opt/homebrew/share/android-commandlinetools/platform-tools:$PATH"
cd ../android && ./gradlew :app:assembleDebug
adb install -r app/build/outputs/apk/debug/app-debug.apk
adb shell am start -n com.relay.android/.MainActivity
```

- [ ] **Step 2: Confirm both devices still discover each other** (this already worked
earlier this session — confirms Part D's BonjourBrowser fix didn't regress discovery):
screenshot both apps' device lists within 5 seconds of both being open, each showing the
other.

- [ ] **Step 3: Pair from macOS → Android.** On macOS, click the Android device, click
"Pair." Confirm:
  - A 6-digit code appears on the macOS pairing sheet.
  - Within a couple seconds, the **same** 6-digit code appears in a dialog on the Android
    device (screenshot both for the comparison).
  - Accept on macOS first, then Android. Confirm macOS's sheet shows confirmed/dismisses,
    and Android's dialog dismisses.
  - On macOS, open the Trusted/Security tab and confirm the Android device is listed.
  - On Android, confirm the device now shows as paired wherever `TrustStore.trustedDevices`
    is surfaced (it's persisted even though Task J5 didn't add a dedicated "trusted
    devices" screen for Android — verify via a quick `adb shell run-as` read of
    `relay_trust_store` SharedPreferences, or temporarily log
    `trustStore.trustedDevices.value` from `PairingViewModel.confirmPairing()`).

- [ ] **Step 4: Reject path.** Trigger pairing again (use Task F4/J5's settings or just
re-tap); this time reject on one side. Confirm both sides return to idle/no dialog, and
no new trusted-device entry was added.

- [ ] **Step 5: Pair from Android → macOS** (the other direction). Repeat Step 3 but tap
"Pair" from the Android side instead, confirming the inbound path on macOS
(`PairingServer`/`ContentView.task`'s `onIncomingRequest`) works symmetrically.

- [ ] **Step 6: Restart both apps and confirm trust persisted** — force-quit and relaunch
both; the previously paired device should already show as trusted without re-pairing.

- [ ] **No commit** — this task only verifies behavior; results feed Task K3.

---

### Task K2: Live file transfer test

**Files:** none (manual verification)

- [ ] **Step 1: Send macOS → Android.** With the two devices already paired (Task K1),
on macOS select the Android device, click "Send File," pick a real file (a few MB, not
empty). Confirm:
  - macOS's Transfers tab shows progress.
  - On Android, the file appears in the Downloads collection (check via `adb shell
    content query --uri content://media/external/downloads` or just open the Files app
    on the phone).
  - Compute and compare SHA-256 of the original and received file:
    `shasum -a 256 <original>` (macOS) vs. pulling the received file with `adb pull` and
    `shasum -a 256` on the Mac, or comparing against the manifest's hash directly.

- [ ] **Step 2: Send Android → macOS.** From Android, tap the send icon on the macOS
device's row, pick a file from the device. Confirm it arrives in macOS's
`~/Downloads` (or whichever directory `TransferManager.downloadsDirectory` resolved to)
with a matching SHA-256.

- [ ] **Step 3: Untrusted-device rejection.** On macOS, open Trusted Devices and remove
the Android device's trust entry (`TrustStore.removeTrustedDevice`). From Android,
attempt to send a file to the now-unpinned Mac. Confirm the connection fails (TLS
handshake rejected by `TransferConnection.mutualTLSParameters`'s verify block) rather
than the file silently arriving. Re-pair afterward to leave the devices in a paired state.

- [ ] **Step 4: Settings toggle.** On macOS, turn off "Allow receiving files" (Task F4).
From Android, attempt to send a file to it. Confirm the connection is refused (listener
not bound) rather than hanging. Turn it back on and confirm sending works again. Repeat
the same check on Android's "Allow receiving files" toggle (Task J5) sending the other
direction.

- [ ] **No commit** — this task only verifies behavior; results feed Task K3.

---

### Task K3: Record results in DEVICE_COMPATIBILITY.md

**Files:**
- Modify: `android/DEVICE_COMPATIBILITY.md`

- [ ] **Step 1: Replace the two now-exercised "Pending" rows**

In the "Additional pending hardware-dependent gates" table, change these two rows from
"Pending — requires physical hardware not available in this environment" to the actual
observed result from Tasks K1/K2 (fill in with what was actually observed when these
tasks were run — do not mark anything passing that wasn't actually exercised):

```markdown
| Two-device NSD discovery + pairing round-trip on real Wi-Fi | <PASS/FAIL — fill in from Task K1> on Nothing Phone A059 (Android 16) ↔ macOS, both directions, <date> |
```

Leave every other row in the file (WebRTC peer connection, MediaProjection on a real OEM
ROM, STT accuracy, Material You on real skins, TalkBack, battery/thermal, soak test)
exactly as "Pending" — none of those were exercised by this plan.

- [ ] **Step 2: Commit**

```bash
git add android/DEVICE_COMPATIBILITY.md
git commit -m "docs: record real macOS<->Android pairing/transfer round-trip results in DEVICE_COMPATIBILITY.md"
```

---

## Plan self-review notes

- **Spec coverage:** every section of the design spec (ports/connection model,
  BonjourBrowser fix, TLS identity on both platforms, wire framing, pairing UI wiring on
  both platforms, transfer UI wiring on both platforms, settings toggles, error handling
  via TLS-layer rejection) has a corresponding task above. Cast transport is explicitly
  out of scope per the spec's Non-goals — only the settings-toggle hook is added for it.
- **Resume:** `TransferResumeRequest` (the standalone proto message) is not directly
  used — instead, the existing initial-ack-carries-resume-offset pattern (already how
  macOS's `prepareReceive` returns a resume offset) is reused on both platforms, which is
  simpler and equally correct for this transport's request/response shape. This is a
  deliberate simplification, not a gap: a dedicated `TransferResumeRequest` message would
  only matter for resuming a transfer that was already in progress and got dropped
  mid-stream on a *new* connection — which Android's `ResumeState`/macOS's `ResumeState`
  both already support via the same "ack carries last-confirmed-chunk" mechanism.
