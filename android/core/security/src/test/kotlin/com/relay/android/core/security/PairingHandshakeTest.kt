package com.relay.android.core.security

import io.mockk.mockk
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class PairingHandshakeTest {

    private val keyManager = mockk<KeyManager>(relaxed = true)
    private val handshake = PairingHandshake(keyManager)

    @Test
    fun `deriveConfirmationCode is symmetric regardless of argument order`() {
        val keyA = byteArrayOf(1, 2, 3, 4, 5)
        val keyB = byteArrayOf(9, 8, 7, 6, 5)

        val codeFromA = handshake.deriveConfirmationCode(keyA, keyB)
        val codeFromB = handshake.deriveConfirmationCode(keyB, keyA)

        assertEquals(codeFromA, codeFromB)
    }

    @Test
    fun `deriveConfirmationCode is symmetric for random-like keys`() {
        val keyA = ByteArray(32) { it.toByte() }
        val keyB = ByteArray(32) { (it * 7 + 3).toByte() }

        val codeFromA = handshake.deriveConfirmationCode(keyA, keyB)
        val codeFromB = handshake.deriveConfirmationCode(keyB, keyA)

        assertEquals(codeFromA, codeFromB)
    }

    @Test
    fun `deriveConfirmationCode returns a zero-padded six digit string`() {
        val keyA = byteArrayOf(0, 0, 0)
        val keyB = byteArrayOf(1, 1, 1)

        val code = handshake.deriveConfirmationCode(keyA, keyB)

        assertTrue("code was '$code'", code.matches(Regex("^\\d{6}$")))
    }

    @Test
    fun `deriveConfirmationCode produces six digit codes across many key pairs`() {
        repeat(20) { seed ->
            val keyA = ByteArray(16) { (it + seed).toByte() }
            val keyB = ByteArray(16) { (it - seed).toByte() }
            val code = handshake.deriveConfirmationCode(keyA, keyB)
            assertTrue("code was '$code'", code.matches(Regex("^\\d{6}$")))
        }
    }

    @Test
    fun `different key pairs produce different codes`() {
        val keyA1 = byteArrayOf(1, 2, 3)
        val keyA2 = byteArrayOf(4, 5, 6)

        val keyB1 = byteArrayOf(10, 20, 30)
        val keyB2 = byteArrayOf(40, 50, 60)

        val codeOne = handshake.deriveConfirmationCode(keyA1, keyB1)
        val codeTwo = handshake.deriveConfirmationCode(keyA2, keyB2)

        assertNotEquals(codeOne, codeTwo)
    }
}
