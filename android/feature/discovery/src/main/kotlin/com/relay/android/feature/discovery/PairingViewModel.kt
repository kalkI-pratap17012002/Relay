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
        data class AwaitingConfirmation(val device: DiscoveredDevice, val code: String) : PairingState
        data class Paired(val device: DiscoveredDevice) : PairingState
        data class Failed(val reason: String) : PairingState
    }

    private val _state = MutableStateFlow<PairingState>(PairingState.Idle)
    val state: StateFlow<PairingState> = _state.asStateFlow()

    fun startPairing(device: DiscoveredDevice, remotePublicKey: ByteArray) {
        try {
            val localPublicKey = keyManager.publicKeyBytes()
            val code = pairingHandshake.deriveConfirmationCode(localPublicKey, remotePublicKey)
            _state.value = PairingState.AwaitingConfirmation(device, code)
        } catch (e: Exception) {
            _state.value = PairingState.Failed(e.message ?: "Failed to start pairing")
        }
    }

    fun confirmPairing(device: DiscoveredDevice, remotePublicKey: ByteArray) {
        try {
            trustStore.trust(
                TrustedDevice(
                    deviceId = device.deviceId,
                    deviceName = device.deviceName,
                    platform = device.platform,
                    publicKey = remotePublicKey,
                    pairedAtMillis = System.currentTimeMillis()
                )
            )
            _state.value = PairingState.Paired(device)
        } catch (e: Exception) {
            _state.value = PairingState.Failed(e.message ?: "Failed to confirm pairing")
        }
    }

    fun rejectPairing() {
        _state.value = PairingState.Idle
    }
}
