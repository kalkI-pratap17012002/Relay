package com.relay.android.core.security

import com.google.protobuf.kotlin.toByteString
import java.security.MessageDigest
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class PairingHandshake @Inject constructor(
    private val keyManager: KeyManager
) {
    fun buildPairingRequest(
        deviceId: String,
        deviceName: String,
        platform: relay.Relay.Platform
    ): relay.Relay.PairingRequest {
        val publicKey = keyManager.publicKeyBytes()
        return relay.pairingRequest {
            this.publicKey = publicKey.toByteString()
            this.deviceId = deviceId
            this.deviceName = deviceName
            this.platform = platform
        }
    }

    fun deriveConfirmationCode(localPublicKey: ByteArray, remotePublicKey: ByteArray): String {
        val comparator = Comparator<ByteArray> { a, b ->
            val minLength = minOf(a.size, b.size)
            for (i in 0 until minLength) {
                val diff = (a[i].toInt() and 0xFF) - (b[i].toInt() and 0xFF)
                if (diff != 0) return@Comparator diff
            }
            a.size - b.size
        }

        val (first, second) = if (comparator.compare(localPublicKey, remotePublicKey) <= 0) {
            localPublicKey to remotePublicKey
        } else {
            remotePublicKey to localPublicKey
        }

        val digest = MessageDigest.getInstance("SHA-256")
        digest.update(first)
        digest.update(second)
        val hash = digest.digest()

        // Must match the Apple-side derivation exactly (4 bytes, big-endian) or pairing codes
        // shown on the two devices will never agree. See /protocol/SPEC.md.
        val first4Bytes = ((hash[0].toLong() and 0xFF) shl 24) or
            ((hash[1].toLong() and 0xFF) shl 16) or
            ((hash[2].toLong() and 0xFF) shl 8) or
            (hash[3].toLong() and 0xFF)
        val code = first4Bytes % 1_000_000
        return code.toString().padStart(6, '0')
    }
}
