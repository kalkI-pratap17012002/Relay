package com.relay.android.core.security

import java.security.SecureRandom
import javax.inject.Inject
import javax.inject.Singleton
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLSocketFactory
import javax.net.ssl.TrustManager

@Singleton
class RelaySslContextFactory @Inject constructor(
    private val trustManager: RelayTrustManager
) {
    fun createSslContext(): SSLContext {
        val context = SSLContext.getInstance("TLS")
        context.init(null, arrayOf<TrustManager>(trustManager), SecureRandom())
        return context
    }

    fun createSocketFactory(): SSLSocketFactory = createSslContext().socketFactory
}
