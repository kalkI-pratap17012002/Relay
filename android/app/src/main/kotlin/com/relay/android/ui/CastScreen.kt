package com.relay.android.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.relay.android.feature.cast.CastSessionState
import com.relay.android.feature.cast.CastViewModel
import com.relay.android.feature.discovery.DeviceListViewModel
import com.relay.android.feature.discovery.DiscoveredDevice
import com.relay.android.feature.discovery.displayIcon

/**
 * Minimal cast screen: pick a discovered device, start/stop a cast session against it, plus
 * Phase 8's live-captioning/subtitle-file controls. The substance of Phase 7 is the
 * signaling/WebRTC wiring in :feature:cast (SignalingClient, WebRtcClient,
 * CastSender/CastReceiver) — this screen is intentionally lightweight, following the same
 * "component exists, polish deferred" scoping used for other screens in prior phases. Reached
 * from [com.relay.android.ui.DeviceListScreen] via MainActivity's minimal state-based screen
 * switcher (no full NavHost in this app — see MainActivity's `Screen` enum doc).
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CastScreen(
    localDeviceId: String,
    frameWidth: Int,
    frameHeight: Int,
    onNavigateBack: () -> Unit = {},
    onNavigateToReceiver: () -> Unit = {},
    onPickSubtitleFile: () -> Unit = {},
    onRequestRecordAudio: () -> Unit = {},
    deviceListViewModel: DeviceListViewModel = hiltViewModel(),
    castViewModel: CastViewModel = hiltViewModel()
) {
    val devices by deviceListViewModel.devices.collectAsStateWithLifecycle()
    val senderState by castViewModel.senderState.collectAsStateWithLifecycle()
    var selectedDevice by remember { mutableStateOf<DiscoveredDevice?>(null) }
    val context = LocalContext.current
    // Shown once per "Start Cast" tap, same conditional-dialog pattern as Phase 8's RECORD_AUDIO
    // rationale (see MainActivity.showRecordAudioRationale) — only surfaced if the system
    // reports Relay isn't already exempt from battery optimization.
    var showBatteryPrompt by remember { mutableStateOf(false) }

    if (showBatteryPrompt) {
        BatteryOptimizationPrompt(onDismiss = { showBatteryPrompt = false })
    }

    Scaffold(
        topBar = { TopAppBar(title = { Text("Relay — Cast") }) }
    ) { padding ->
        Column(modifier = Modifier.fillMaxSize().padding(padding)) {
            Text(
                text = "Status: ${senderState.describe()}",
                modifier = Modifier.padding(16.dp)
            )

            LazyColumn(modifier = Modifier.fillMaxWidth().weight(1f).padding(horizontal = 16.dp)) {
                items(devices, key = { it.deviceId }) { device ->
                    CastTargetRow(
                        device = device,
                        selected = device.deviceId == selectedDevice?.deviceId,
                        onClick = { selectedDevice = device }
                    )
                }
            }

            Row(modifier = Modifier.fillMaxWidth().padding(16.dp)) {
                Button(
                    onClick = {
                        val target = selectedDevice ?: return@Button
                        if (!isIgnoringBatteryOptimizations(context) &&
                            !hasUserDismissedBatteryPrompt(context)
                        ) {
                            showBatteryPrompt = true
                        }
                        castViewModel.startCast(
                            targetDeviceId = target.deviceId,
                            targetHost = target.host,
                            localDeviceId = localDeviceId,
                            frameWidth = frameWidth,
                            frameHeight = frameHeight
                        )
                    },
                    enabled = selectedDevice != null
                ) {
                    Text("Start Cast")
                }
                Spacer(modifier = Modifier.height(8.dp))
                Button(onClick = { castViewModel.stopCast() }) {
                    Text("Stop Cast")
                }
            }

            // Phase 8: live speech-to-text captioning and pre-timed subtitle-file controls.
            // startLiveCaptioning() is safe to call before RECORD_AUDIO is granted — SpeechTranscriber
            // checks SpeechRecognizer.isRecognitionAvailable() and the recognizer itself reports a
            // missing-permission condition via RecognitionListener.onError rather than throwing, so
            // tapping "Start" before/without granting the permission degrades gracefully (no crash,
            // simply no transcription results).
            Row(modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp)) {
                Button(onClick = onRequestRecordAudio) {
                    Text("Enable Live Captions")
                }
                Spacer(modifier = Modifier.height(8.dp))
                Button(
                    onClick = { castViewModel.startLiveCaptioning("en-US") },
                    enabled = senderState is CastSessionState.Connected
                ) {
                    Text("Start Captions")
                }
            }
            Row(modifier = Modifier.fillMaxWidth().padding(16.dp)) {
                Button(onClick = { castViewModel.stopLiveCaptioning() }) {
                    Text("Stop Captions")
                }
                Spacer(modifier = Modifier.height(8.dp))
                Button(onClick = onPickSubtitleFile) {
                    Text("Load Subtitle File")
                }
            }
            Row(modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 0.dp).padding(bottom = 16.dp)) {
                Button(onClick = onNavigateToReceiver) {
                    Text("View as Receiver")
                }
                Spacer(modifier = Modifier.height(8.dp))
                Button(onClick = onNavigateBack) {
                    Text("Back")
                }
            }
        }
    }
}

@Composable
private fun CastTargetRow(device: DiscoveredDevice, selected: Boolean, onClick: () -> Unit) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(vertical = 8.dp)
    ) {
        Text(
            text = "${if (selected) "●" else "○"} ${device.platform.displayIcon()} ${device.deviceName}",
        )
    }
}

private fun CastSessionState.describe(): String = when (this) {
    is CastSessionState.Idle -> "Idle"
    is CastSessionState.Connecting -> "Connecting to $targetDeviceId..."
    is CastSessionState.Connected -> "Connected to $targetDeviceId"
    is CastSessionState.Failed -> "Failed: $reason"
    is CastSessionState.Disconnected -> "Disconnected"
}
