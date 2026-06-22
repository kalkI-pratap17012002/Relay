package com.relay.android.core.security

import io.mockk.every
import io.mockk.mockk
import kotlinx.coroutines.flow.MutableStateFlow
import org.junit.Assert.assertThrows
import org.junit.Test
import java.security.PublicKey
import java.security.cert.CertificateException
import java.security.cert.X509Certificate

class RelayTrustManagerTest {

    private fun certWithPublicKeyBytes(bytes: ByteArray): X509Certificate {
        val publicKey = mockk<PublicKey>()
        every { publicKey.encoded } returns bytes

        val certificate = mockk<X509Certificate>()
        every { certificate.publicKey } returns publicKey
        return certificate
    }

    private fun trustedDevice(deviceId: String, publicKey: ByteArray) = TrustedDevice(
        deviceId = deviceId,
        deviceName = "Device-$deviceId",
        platform = relay.Relay.Platform.PLATFORM_ANDROID,
        publicKey = publicKey,
        pairedAtMillis = 1_000L
    )

    private fun trustManagerWithTrustedDevices(devices: List<TrustedDevice>): RelayTrustManager {
        val trustStore = mockk<TrustStore>()
        every { trustStore.trustedDevices } returns MutableStateFlow(devices)
        return RelayTrustManager(trustStore)
    }

    @Test
    fun `checkServerTrusted does not throw when certificate public key matches a trusted device`() {
        val trustedKey = byteArrayOf(1, 2, 3, 4, 5)
        val trustManager = trustManagerWithTrustedDevices(
            listOf(trustedDevice("device-1", trustedKey))
        )
        val chain = arrayOf(certWithPublicKeyBytes(trustedKey))

        trustManager.checkServerTrusted(chain, "ECDHE_ECDSA")
    }

    @Test
    fun `checkServerTrusted throws CertificateException when public key matches no trusted device`() {
        val trustedKey = byteArrayOf(1, 2, 3, 4, 5)
        val unknownKey = byteArrayOf(9, 9, 9, 9, 9)
        val trustManager = trustManagerWithTrustedDevices(
            listOf(trustedDevice("device-1", trustedKey))
        )
        val chain = arrayOf(certWithPublicKeyBytes(unknownKey))

        assertThrows(CertificateException::class.java) {
            trustManager.checkServerTrusted(chain, "ECDHE_ECDSA")
        }
    }

    @Test
    fun `checkClientTrusted does not throw when certificate public key matches a trusted device`() {
        val trustedKey = byteArrayOf(5, 4, 3, 2, 1)
        val trustManager = trustManagerWithTrustedDevices(
            listOf(trustedDevice("device-2", trustedKey))
        )
        val chain = arrayOf(certWithPublicKeyBytes(trustedKey))

        trustManager.checkClientTrusted(chain, "ECDHE_ECDSA")
    }

    @Test
    fun `checkClientTrusted throws CertificateException when chain is empty`() {
        val trustManager = trustManagerWithTrustedDevices(emptyList())

        assertThrows(CertificateException::class.java) {
            trustManager.checkClientTrusted(arrayOf(), "ECDHE_ECDSA")
        }
    }

    @Test
    fun `getAcceptedIssuers returns empty array`() {
        val trustManager = trustManagerWithTrustedDevices(emptyList())

        val issuers = trustManager.acceptedIssuers

        assert(issuers.isEmpty())
    }
}
