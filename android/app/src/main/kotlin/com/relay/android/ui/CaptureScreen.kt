package com.relay.android.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.relay.android.feature.capture.CaptureStatus
import com.relay.android.feature.capture.CaptureViewModel

/**
 * `onRequestCapture` must be supplied by the hosting Activity because launching the
 * MediaProjection consent dialog requires an ActivityResultLauncher, which can only be
 * registered/launched from an Activity (not from a Composable or ViewModel). Not yet wired
 * into a NavHost — same "component exists, full nav wiring deferred" pattern already
 * established for PairingScreen/TrustedDevicesScreen/TransferScreen in prior phases.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CaptureScreen(
    onRequestCapture: () -> Unit,
    viewModel: CaptureViewModel = hiltViewModel()
) {
    val status by viewModel.status.collectAsStateWithLifecycle()
    Scaffold(topBar = { TopAppBar(title = { Text("Screen Capture") }) }) { padding ->
        Column(
            modifier = Modifier.padding(padding).fillMaxSize(),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            when (val s = status) {
                is CaptureStatus.Idle -> {
                    Text("Not capturing")
                    Button(onClick = onRequestCapture) { Text("Start Capture") }
                }
                is CaptureStatus.Capturing -> {
                    Text("Capturing ${s.widthPx}x${s.heightPx} — ${s.framesCaptured} frames")
                    Button(onClick = { viewModel.stopCapture() }) { Text("Stop") }
                }
                is CaptureStatus.PermissionDenied -> {
                    Text("Permission denied. Screen capture requires user consent.")
                    Button(onClick = onRequestCapture) { Text("Try Again") }
                }
                is CaptureStatus.Stopped -> {
                    Text("Stopped — captured ${s.totalFrames} frames over ${s.durationMillis}ms")
                    Button(onClick = onRequestCapture) { Text("Start Capture") }
                }
                is CaptureStatus.Error -> {
                    Text("Error: ${s.message}")
                    Button(onClick = onRequestCapture) { Text("Retry") }
                }
            }
        }
    }
}
