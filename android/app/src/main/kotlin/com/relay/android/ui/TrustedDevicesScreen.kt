package com.relay.android.ui

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.relay.android.core.security.TrustedDevice
import com.relay.android.feature.discovery.displayIcon

@Composable
fun TrustedDevicesScreen(
    trustedDevices: List<TrustedDevice>,
    onRevoke: (String) -> Unit
) {
    if (trustedDevices.isEmpty()) {
        Box(
            modifier = Modifier.fillMaxSize().padding(16.dp),
            contentAlignment = Alignment.Center
        ) {
            Text("No trusted devices")
        }
    } else {
        LazyColumn(modifier = Modifier.fillMaxSize()) {
            items(trustedDevices, key = { it.deviceId }) { device ->
                TrustedDeviceRow(device, onRevoke)
            }
        }
    }
}

@Composable
private fun TrustedDeviceRow(device: TrustedDevice, onRevoke: (String) -> Unit) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(16.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(modifier = Modifier.fillMaxWidth().padding(end = 8.dp)) {
            Text("${device.platform.displayIcon()} ${device.deviceName}")
            Text("Paired at ${device.pairedAtMillis}")
        }
        IconButton(onClick = { onRevoke(device.deviceId) }) {
            Icon(Icons.Default.Delete, contentDescription = "Revoke trust for ${device.deviceName}")
        }
    }
}
