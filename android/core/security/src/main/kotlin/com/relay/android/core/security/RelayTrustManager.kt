package com.relay.android.core.security

import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import javax.inject.Inject
import javax.inject.Singleton
import javax.net.ssl.X509TrustManager

@Singleton
class RelayTrustManager @Inject constructor(
    private val trustStore: TrustStore
) : X509TrustManager {

    override fun checkClientTrusted(chain: Array<out X509Certificate>?, authType: String?) {
        verifyTrusted(chain)
    }

    override fun checkServerTrusted(chain: Array<out X509Certificate>?, authType: String?) {
        verifyTrusted(chain)
    }

    // Intentionally empty: this trust manager uses certificate pinning against the local
    // trust store, not a CA chain — there are no "accepted issuers" in the traditional sense.
    override fun getAcceptedIssuers(): Array<X509Certificate> = arrayOf()

    private fun verifyTrusted(chain: Array<out X509Certificate>?) {
        if (chain == null || chain.isEmpty()) {
            throw CertificateException("Unpaired device — certificate not in trust store")
        }

        val trustedDevices = trustStore.trustedDevices.value
        val isTrusted = chain.any { certificate ->
            val certPublicKey = certificate.publicKey.encoded
            trustedDevices.any { device -> device.publicKey.contentEquals(certPublicKey) }
        }

        if (!isTrusted) {
            throw CertificateException("Unpaired device — certificate not in trust store")
        }
    }
}
