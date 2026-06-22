package com.relay.android.core.security

import io.mockk.mockk
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Test

class RelaySslContextFactoryTest {

    private val trustManager: RelayTrustManager = mockk(relaxed = true)
    private val factory = RelaySslContextFactory(trustManager)

    @Test
    fun `createSslContext returns an initialized TLS SSLContext`() {
        val sslContext = factory.createSslContext()

        assertNotNull(sslContext)
        assertEquals("TLS", sslContext.protocol)
    }

    @Test
    fun `createSocketFactory returns a non-null SSLSocketFactory`() {
        val socketFactory = factory.createSocketFactory()

        assertNotNull(socketFactory)
    }
}
