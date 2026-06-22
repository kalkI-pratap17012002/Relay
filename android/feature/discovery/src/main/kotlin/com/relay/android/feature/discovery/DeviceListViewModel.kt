package com.relay.android.feature.discovery

import androidx.lifecycle.ViewModel
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.StateFlow
import javax.inject.Inject

@HiltViewModel
class DeviceListViewModel @Inject constructor(
    private val discovery: NsdDiscovery
) : ViewModel() {
    val devices: StateFlow<List<DiscoveredDevice>> = discovery.devices

    init {
        discovery.startDiscovery()
    }

    fun refresh() = discovery.refresh()

    override fun onCleared() {
        discovery.stopDiscovery()
    }
}
