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
