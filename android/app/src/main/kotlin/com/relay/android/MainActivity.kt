package com.relay.android

import android.Manifest
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.Log
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Modifier
import com.relay.android.ui.DeviceListScreen
import dagger.hilt.android.AndroidEntryPoint

@AndroidEntryPoint
class MainActivity : ComponentActivity() {

    private val requestNearbyWifiPermission =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) { /* best-effort */ }

    /**
     * Holds a URI received via the Android share sheet (ACTION_SEND). There is no working
     * network transport yet (Phase 7/8 wires the wire protocol over the TLS sockets that
     * core/security already prepares), so for Phase 4 we just demonstrate the share intent is
     * received correctly rather than wiring a full "pick a device and send" flow.
     */
    private val sharedFileUri = mutableStateOf<Uri?>(null)

    // NOTE: com.relay.android.ui.TransferScreen (transfer progress + history UI, Phase 4) exists
    // and is independently correct/testable, but is not yet wired into navigation here — same
    // "component exists, full nav wiring deferred" pattern already established for
    // PairingScreen/TrustedDevicesScreen in Phases 2-3. There is no NavHost in this app yet, so
    // introducing one solely to reach this single screen is out of scope; real nav wiring lands
    // once the transport layer (Phase 7/8) drives actual transfer state.

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            requestNearbyWifiPermission.launch(Manifest.permission.NEARBY_WIFI_DEVICES)
        }

        handleShareIntent(intent)

        setContent {
            MaterialTheme {
                Surface(modifier = Modifier.fillMaxSize()) {
                    DeviceListScreen()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleShareIntent(intent)
    }

    private fun handleShareIntent(intent: Intent?) {
        if (intent?.action == Intent.ACTION_SEND) {
            @Suppress("DEPRECATION")
            val uri = intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
            if (uri != null) {
                sharedFileUri.value = uri
                Log.d("MainActivity", "Received shared file URI: $uri")
            }
        }
    }
}
