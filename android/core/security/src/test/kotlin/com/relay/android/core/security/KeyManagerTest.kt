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
}
