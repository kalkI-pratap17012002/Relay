package com.relay.android.feature.discovery

import androidx.lifecycle.ViewModel
import com.relay.android.core.security.KeyManager
import com.relay.android.core.security.PairingHandshake
import com.relay.android.core.security.TrustStore
import com.relay.android.core.security.TrustedDevice
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import javax.inject.Inject

@HiltViewModel
class PairingViewModel @Inject constructor(
    private val keyManager: KeyManager,
    private val pairingHandshake: PairingHandshake,
    private val trustStore: TrustStore,
    private val deviceRegistry: DeviceRegistry
) : ViewModel() {
    sealed interface PairingState {
        object Idle : PairingState

        // Note: default data class equality uses reference equality for the ByteArray field
        // (remotePublicKey). This is acceptable here because PairingState is consumed by the UI
        // via `is` checks and field access, not `==`/`equals` comparisons.
        data class AwaitingConfirmation(
            val device: DiscoveredDevice,
            val code: String,
            val remotePublicKey: ByteArray
        ) : PairingState

        data class Paired(val device: DiscoveredDevice) : PairingState
        data class Failed(val reason: String) : PairingState
    }

    private val _state = MutableStateFlow<PairingState>(PairingState.Idle)
    val state: StateFlow<PairingState> = _state.asStateFlow()

    fun startPairing(device: DiscoveredDevice, remotePublicKey: ByteArray) {
        try {
            val localPublicKey = keyManager.publicKeyBytes()
            val code = pairingHandshake.deriveConfirmationCode(localPublicKey, remotePublicKey)
            _state.value = PairingState.AwaitingConfirmation(device, code, remotePublicKey)
        } catch (e: Exception) {
            _state.value = PairingState.Failed(e.message ?: "Failed to start pairing")
        }
    }

    fun confirmPairing() {
        val current = _state.value
        if (current !is PairingState.AwaitingConfirmation) {
            _state.value = PairingState.Failed("confirmPairing called with no pairing in progress")
            return
        }
        try {
            trustStore.trust(
                TrustedDevice(
                    deviceId = current.device.deviceId,
                    deviceName = current.device.deviceName,
                    platform = current.device.platform,
                    publicKey = current.remotePublicKey,
                    pairedAtMillis = System.currentTimeMillis()
                )
            )
            _state.value = PairingState.Paired(current.device)
        } catch (e: Exception) {
            _state.value = PairingState.Failed(e.message ?: "Failed to confirm pairing")
        }
    }

    fun rejectPairing() {
        _state.value = PairingState.Idle
    }
}
