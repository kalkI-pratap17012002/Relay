package com.relay.android.core.security

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyInfo
import android.security.keystore.KeyProperties
import java.security.KeyFactory
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.PrivateKey
import java.security.PublicKey
import java.security.Signature
import java.security.interfaces.ECPublicKey
import java.security.spec.ECGenParameterSpec
import javax.inject.Inject
import javax.inject.Singleton

private const val KEYSTORE_PROVIDER = "AndroidKeyStore"
private const val KEY_ALIAS = "relay_device_identity_key"

@Singleton
class KeyManager @Inject constructor() {
    private val keyStore: KeyStore = KeyStore.getInstance(KEYSTORE_PROVIDER).apply { load(null) }

    @Volatile
    private var cachedKeyPair: Pair<PublicKey, PrivateKey>? = null

    @Synchronized
    fun getOrCreateKeyPair(): Pair<PublicKey, PrivateKey> {
        cachedKeyPair?.let { return it }

        val existingEntry = keyStore.getEntry(KEY_ALIAS, null) as? KeyStore.PrivateKeyEntry
        if (existingEntry != null) {
            val result = existingEntry.certificate.publicKey to existingEntry.privateKey
            cachedKeyPair = result
            return result
        }

        val keyPairGenerator = KeyPairGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_EC,
            KEYSTORE_PROVIDER
        )
        val parameterSpec = KeyGenParameterSpec.Builder(
            KEY_ALIAS,
            KeyProperties.PURPOSE_SIGN or KeyProperties.PURPOSE_VERIFY
        )
            .setDigests(KeyProperties.DIGEST_SHA256)
            .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
            .build()
        keyPairGenerator.initialize(parameterSpec)
        val keyPair = keyPairGenerator.generateKeyPair()
        val result = keyPair.public to keyPair.private
        cachedKeyPair = result
        return result
    }

    /**
     * Returns the raw uncompressed EC point (04 || x || y, 65 bytes for P-256).
     * This format matches iOS/macOS CryptoKit's x963Representation and Web
     * SubtleCrypto's 'raw' export, so confirmation codes derived from these
     * bytes agree across all platforms.
     */
    fun publicKeyBytes(): ByteArray {
        val (publicKey, _) = getOrCreateKeyPair()
        val ecKey = publicKey as ECPublicKey
        val x = ecKey.w.affineX.toByteArray()
        val y = ecKey.w.affineY.toByteArray()
        val raw = ByteArray(65)
        raw[0] = 0x04
        val xTrimmed = if (x.size > 32 && x[0] == 0.toByte()) x.copyOfRange(1, x.size) else x
        val yTrimmed = if (y.size > 32 && y[0] == 0.toByte()) y.copyOfRange(1, y.size) else y
        System.arraycopy(xTrimmed, 0, raw, 1 + (32 - xTrimmed.size), xTrimmed.size)
        System.arraycopy(yTrimmed, 0, raw, 33 + (32 - yTrimmed.size), yTrimmed.size)
        return raw
    }

    fun sign(data: ByteArray): ByteArray {
        val (_, privateKey) = getOrCreateKeyPair()
        val signature = Signature.getInstance("SHA256withECDSA")
        signature.initSign(privateKey)
        signature.update(data)
        return signature.sign()
    }

    fun isHardwareBacked(): Boolean {
        return try {
            val (_, privateKey) = getOrCreateKeyPair()
            val factory = KeyFactory.getInstance(privateKey.algorithm, KEYSTORE_PROVIDER)
            val keyInfo = factory.getKeySpec(privateKey, KeyInfo::class.java) as KeyInfo
            keyInfo.isInsideSecureHardware
        } catch (e: Exception) {
            android.util.Log.w("KeyManager", "Failed to determine hardware-backed status", e)
            false
        }
    }
}
