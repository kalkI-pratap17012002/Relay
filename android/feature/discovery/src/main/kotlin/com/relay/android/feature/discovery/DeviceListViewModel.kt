package com.relay.android.feature.discovery

import androidx.lifecycle.ViewModel
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.StateFlow
import java.net.ServerSocket
import javax.inject.Inject

@HiltViewModel
class DeviceListViewModel @Inject constructor(
    private val discovery: NsdDiscovery
) : ViewModel() {
    val devices: StateFlow<List<DiscoveredDevice>> = discovery.devices

    // No raw TCP transfer/cast server exists locally (transport is WebRTC), so this
    // socket is never accepted on — it only reserves a real ephemeral port to satisfy
    // the DNS-SD SRV record, mirroring BonjourAdvertiser's dummy NWListener on macOS/iOS.
    private val advertisingSocket = ServerSocket(0)

    init {
        discovery.startDiscovery()
        discovery.startAdvertising(advertisingSocket.localPort)
    }

    fun refresh() = discovery.refresh()

    override fun onCleared() {
        discovery.stopDiscovery()
        discovery.stopAdvertising()
        advertisingSocket.close()
    }
}
