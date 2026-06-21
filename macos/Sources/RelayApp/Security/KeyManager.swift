import Foundation
import Security
import CryptoKit

final class KeyManager: Sendable {
    static let shared = KeyManager()

    private let keychainService = "com.relay.keymanager"
    private let privateKeyTag = "com.relay.device.privatekey"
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

    private func createSelfSignedCertificate(privateKey: P256.Signing.PrivateKey) throws -> Data {
        // Build a minimal DER-encoded self-signed X.509 certificate
        let publicKeyData = privateKey.publicKey.x963Representation
        let now = Date()
        let oneYear: TimeInterval = 365 * 24 * 60 * 60

        let tbsCertificate = buildTBSCertificate(
            publicKey: publicKeyData,
            notBefore: now,
            notAfter: now.addingTimeInterval(oneYear)
        )

        let signature = try privateKey.signature(for: tbsCertificate)
        let signatureData = signature.derRepresentation

        return buildX509Certificate(tbsCertificate: tbsCertificate, signature: signatureData)
    }

    private func buildTBSCertificate(publicKey: Data, notBefore: Date, notAfter: Date) -> Data {
        var tbs = Data()

        // Version: v3 (explicitly tagged)
        tbs.append(contentsOf: derTag(0xA0, data: derInteger(Data([0x02]))))
        // Serial number
        tbs.append(derInteger(Data([0x01])))
        // Signature algorithm: ecdsaWithSHA256 (1.2.840.10045.4.3.2)
        tbs.append(derSequence(data: derOID([1, 2, 840, 10045, 4, 3, 2])))
        // Issuer: CN=Relay Device
        tbs.append(buildRelayDN())
        // Validity
        tbs.append(derSequence(data: derUTCTime(notBefore) + derUTCTime(notAfter)))
        // Subject: CN=Relay Device
        tbs.append(buildRelayDN())
        // Subject Public Key Info: EC P-256
        tbs.append(buildSubjectPublicKeyInfo(publicKey))

        return derSequence(data: tbs)
    }

    private func buildRelayDN() -> Data {
        let cnOID = derOID([2, 5, 4, 3]) // commonName
        let cnValue = derUTF8String("Relay Device")
        let atv = derSequence(data: cnOID + cnValue)
        let rdnSet = derSet(data: atv)
        return derSequence(data: rdnSet)
    }

    private func buildSubjectPublicKeyInfo(_ publicKey: Data) -> Data {
        let ecPublicKeyOID = derOID([1, 2, 840, 10045, 2, 1])
        let p256OID = derOID([1, 2, 840, 10045, 3, 1, 7])
        let algorithmId = derSequence(data: ecPublicKeyOID + p256OID)
        let keyBits = derBitString(publicKey)
        return derSequence(data: algorithmId + keyBits)
    }

    private func buildX509Certificate(tbsCertificate: Data, signature: Data) -> Data {
        var cert = Data()
        cert.append(tbsCertificate)
        cert.append(derSequence(data: derOID([1, 2, 840, 10045, 4, 3, 2])))

        // Unwrap the DER signature to raw r||s for the bit string
        cert.append(derBitString(signature))

        return derSequence(data: cert)
    }

    // MARK: - DER Encoding Helpers

    private func derTag(_ tag: UInt8, data: Data) -> Data {
        var result = Data([tag])
        result.append(contentsOf: derLength(data.count))
        result.append(data)
        return result
    }

    private func derSequence(data: Data) -> Data {
        derTag(0x30, data: data)
    }

    private func derSet(data: Data) -> Data {
        derTag(0x31, data: data)
    }

    private func derInteger(_ value: Data) -> Data {
        var intData = value
        if let first = intData.first, first & 0x80 != 0 {
            intData.insert(0x00, at: 0)
        }
        return derTag(0x02, data: intData)
    }

    private func derBitString(_ data: Data) -> Data {
        var bs = Data([0x00]) // no unused bits
        bs.append(data)
        return derTag(0x03, data: bs)
    }

    private func derOID(_ components: [UInt]) -> Data {
        guard components.count >= 2 else { return Data() }
        var encoded = Data()
        encoded.append(UInt8(components[0] * 40 + components[1]))
        for i in 2..<components.count {
            encoded.append(contentsOf: encodeOIDComponent(components[i]))
        }
        return derTag(0x06, data: encoded)
    }

    private func encodeOIDComponent(_ value: UInt) -> [UInt8] {
        if value < 128 {
            return [UInt8(value)]
        }
        var result: [UInt8] = []
        var v = value
        result.append(UInt8(v & 0x7F))
        v >>= 7
        while v > 0 {
            result.append(UInt8(v & 0x7F) | 0x80)
            v >>= 7
        }
        return result.reversed()
    }

    private func derUTF8String(_ string: String) -> Data {
        derTag(0x0C, data: Data(string.utf8))
    }

    private func derUTCTime(_ date: Date) -> Data {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyMMddHHmmss"
        formatter.timeZone = TimeZone(identifier: "UTC")
        let str = formatter.string(from: date) + "Z"
        return derTag(0x17, data: Data(str.utf8))
    }

    private func derLength(_ length: Int) -> [UInt8] {
        if length < 128 {
            return [UInt8(length)]
        } else if length < 256 {
            return [0x81, UInt8(length)]
        } else {
            return [0x82, UInt8(length >> 8), UInt8(length & 0xFF)]
        }
    }

    // MARK: - Keychain Operations

    private func storePrivateKey(_ key: P256.Signing.PrivateKey) throws {
        try deletePrivateKey()

        let keyData = key.x963Representation
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: privateKeyTag,
            kSecValueData as String: keyData,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]

        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeyManagerError.keychainError(status)
        }
    }

    private func loadPrivateKey() throws -> P256.Signing.PrivateKey? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: privateKeyTag,
            kSecReturnData as String: true,
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw KeyManagerError.keychainError(status)
        }

        return try P256.Signing.PrivateKey(x963Representation: data)
    }

    private func deletePrivateKey() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: privateKeyTag,
        ]
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            throw KeyManagerError.keychainError(status)
        }
    }

    private func storeCertificate(_ data: Data, label: String) throws {
        try deleteCertificate(label: label)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: "cert:\(label)",
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]

        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeyManagerError.keychainError(status)
        }
    }

    private func loadCertificate(label: String) throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: "cert:\(label)",
            kSecReturnData as String: true,
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw KeyManagerError.keychainError(status)
        }
        return data
    }

    private func deleteCertificate(label: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: "cert:\(label)",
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

    var errorDescription: String? {
        switch self {
        case .keychainError(let status):
            return "Keychain error: \(status)"
        case .certificateCreationFailed:
            return "Failed to create self-signed certificate"
        case .invalidKeyData:
            return "Invalid key data"
        }
    }
}
