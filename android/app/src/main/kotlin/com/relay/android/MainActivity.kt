package com.relay.android

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.Log
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.material3.windowsizeclass.ExperimentalMaterial3WindowSizeClassApi
import androidx.compose.material3.windowsizeclass.calculateWindowSizeClass
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.lifecycle.lifecycleScope
import com.relay.android.capture.CaptureService
import com.relay.android.feature.capture.CaptureConfig
import com.relay.android.feature.capture.CaptureViewModel
import com.relay.android.feature.cast.CastViewModel
import com.relay.android.feature.discovery.DeviceRegistry
import com.relay.android.feature.subtitles.SubtitleFileLoader
import com.relay.android.tile.CastTileService
import com.relay.android.ui.CastReceiverScreen
import com.relay.android.ui.CastScreen
import com.relay.android.ui.DeviceListScreen
import com.relay.android.ui.isExpandedLayout
import com.relay.android.ui.theme.RelayTheme
import dagger.hilt.android.AndroidEntryPoint
import kotlinx.coroutines.launch
import javax.inject.Inject

private enum class Screen { DEVICES, CAST, CAST_RECEIVER }

@AndroidEntryPoint
class MainActivity : ComponentActivity() {

    private val captureViewModel: CaptureViewModel by viewModels()
    private val castViewModel: CastViewModel by viewModels()

    @Inject
    lateinit var subtitleFileLoader: SubtitleFileLoader

    @Inject
    lateinit var deviceRegistry: DeviceRegistry

    private val requestNearbyWifiPermission =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) { /* best-effort */ }

    /** Phase 8: requests RECORD_AUDIO for SpeechRecognizer-backed live captioning, same
     * best-effort RequestPermission pattern as [requestNearbyWifiPermission] — captioning simply
     * stays unavailable (SpeechTranscriber.isAvailable()/start() no-op) if denied. Fired only after
     * the user dismisses the rationale dialog (see [showRecordAudioRationale]), and only once the
     * user has actually initiated live captioning from [com.relay.android.ui.CastScreen] — not
     * unconditionally at app startup. */
    private val requestRecordAudioPermission =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) { /* best-effort */ }

    /** Controls visibility of the RECORD_AUDIO rationale dialog (spec requires a runtime request
     * AND a rationale dialog, not just the bare system prompt). Set to true by
     * [requestRecordAudioWithRationale], which is wired to the "Enable Live Captions" action on
     * [com.relay.android.ui.CastScreen] rather than fired unconditionally from [onCreate]. */
    private var showRecordAudioRationale by mutableStateOf(false)

    /** Minimal top-level screen switcher. This app has no NavHost (deferred since Phase 2 — see
     * the doc comments on PairingScreen/TransferScreen for the established pattern); Phase 8 adds
     * just enough state-based switching to make CastScreen/CastReceiverScreen and their
     * live-captioning/file-picker actions actually reachable from the UI, without introducing a
     * full navigation framework for three screens. */
    private var currentScreen by mutableStateOf(Screen.DEVICES)

    /** Shows the RECORD_AUDIO rationale dialog; the actual permission request only fires once the
     * user taps "Continue" on that dialog. Called from CastScreen's "Enable Live Captions" button. */
    fun requestRecordAudioWithRationale() {
        showRecordAudioRationale = true
    }

    /**
     * Lets the user pick a local .srt/.vtt file to transmit as pre-timed subtitle cues during an
     * active cast session, as an alternative to live speech-to-text captioning. Parses the file
     * with [SubtitleFileLoader] and hands the resulting cues to [CastViewModel.sendPretimedCues],
     * which schedules sending each cue at its file-authored relative timing.
     */
    private val subtitleFilePickerLauncher =
        registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
            uri?.let {
                contentResolver.openInputStream(it)?.use { stream ->
                    val cues = subtitleFileLoader.parse(stream)
                    castViewModel.sendPretimedCues(cues)
                }
            }
        }

    /** Launches the system file picker for SRT/VTT subtitle files. */
    fun pickSubtitleFile() {
        subtitleFilePickerLauncher.launch(arrayOf("*/*"))
    }

    /**
     * Receives the result of the system MediaProjection consent dialog. The launcher itself
     * must live on the Activity (ActivityResultContracts require an Activity/Fragment host),
     * but the resulting (resultCode, data) pair is immediately handed off to CaptureViewModel,
     * which delegates into the Hilt-provided MediaProjectionCapture singleton — keeping the
     * Activity a thin entry point rather than holding capture logic itself.
     */
    private val mediaProjectionLauncher =
        registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
            val data = result.data
            if (result.resultCode == Activity.RESULT_OK && data != null) {
                CaptureService.start(this)
                val metrics = resources.displayMetrics
                val config = CaptureConfig(
                    widthPx = metrics.widthPixels,
                    heightPx = metrics.heightPixels,
                    densityDpi = metrics.densityDpi
                )
                captureViewModel.startCapture(result.resultCode, data, config)
            } else {
                Log.w("MainActivity", "Screen capture permission denied by user")
                captureViewModel.onPermissionDenied()
            }
        }

    /** Launches the system MediaProjection consent dialog. Must be called from the Activity. */
    fun requestScreenCapture() {
        val projectionManager = getSystemService(MediaProjectionManager::class.java)
        mediaProjectionLauncher.launch(projectionManager.createScreenCaptureIntent())
    }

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

    @OptIn(ExperimentalMaterial3WindowSizeClassApi::class)
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            requestNearbyWifiPermission.launch(Manifest.permission.NEARBY_WIFI_DEVICES)
        }

        handleShareIntent(intent)
        handleTileActionIntent(intent)

        // Stop the foreground CaptureService once capture is no longer active (system-stopped,
        // user-stopped, denied, or errored). CaptureScreen/CaptureViewModel drive the
        // MediaProjection lifecycle itself; this only keeps the foreground-service ref-count in
        // sync so we don't leave a "Screen capture active" notification stuck after the fact.
        lifecycleScope.launch {
            captureViewModel.status.collect { status ->
                if (status is com.relay.android.feature.capture.CaptureStatus.Stopped ||
                    status is com.relay.android.feature.capture.CaptureStatus.Error
                ) {
                    CaptureService.stop(this@MainActivity)
                }
            }
        }

        setContent {
            val windowSizeClass = calculateWindowSizeClass(this)

            RelayTheme {
                Surface(modifier = Modifier.fillMaxSize()) {
                    if (isExpandedLayout(windowSizeClass)) {
                        // Tablet/foldable/large-screen layout: device list and the current
                        // cast-related screen shown side by side, instead of the phone's
                        // single-screen-at-a-time switcher below. Kept intentionally minimal —
                        // reuses the exact same screen composables, no new screen content.
                        Row(modifier = Modifier.fillMaxSize()) {
                            Box(modifier = Modifier.weight(1f)) {
                                DeviceListScreen(onNavigateToCast = { currentScreen = Screen.CAST })
                            }
                            Box(modifier = Modifier.weight(1f)) {
                                ScreenContent(
                                    screen = currentScreen,
                                    deviceRegistry = deviceRegistry,
                                    castViewModel = castViewModel,
                                    frameWidth = resources.displayMetrics.widthPixels,
                                    frameHeight = resources.displayMetrics.heightPixels,
                                    onNavigateBack = { currentScreen = Screen.DEVICES },
                                    onNavigateToReceiver = { currentScreen = Screen.CAST_RECEIVER },
                                    onNavigateBackFromReceiver = { currentScreen = Screen.CAST },
                                    onPickSubtitleFile = { pickSubtitleFile() },
                                    onRequestRecordAudio = { requestRecordAudioWithRationale() }
                                )
                            }
                        }
                    } else {
                        if (currentScreen == Screen.DEVICES) {
                            DeviceListScreen(
                                onNavigateToCast = { currentScreen = Screen.CAST }
                            )
                        } else {
                            ScreenContent(
                                screen = currentScreen,
                                deviceRegistry = deviceRegistry,
                                castViewModel = castViewModel,
                                frameWidth = resources.displayMetrics.widthPixels,
                                frameHeight = resources.displayMetrics.heightPixels,
                                onNavigateBack = { currentScreen = Screen.DEVICES },
                                onNavigateToReceiver = { currentScreen = Screen.CAST_RECEIVER },
                                onNavigateBackFromReceiver = { currentScreen = Screen.CAST },
                                onPickSubtitleFile = { pickSubtitleFile() },
                                onRequestRecordAudio = { requestRecordAudioWithRationale() }
                            )
                        }
                    }
                }

                if (showRecordAudioRationale) {
                    AlertDialog(
                        onDismissRequest = { showRecordAudioRationale = false },
                        title = { Text("Microphone access") },
                        text = {
                            Text(
                                "Relay uses on-device speech recognition to generate live " +
                                    "captions for your screen cast. Audio is processed locally " +
                                    "and never leaves your device."
                            )
                        },
                        confirmButton = {
                            TextButton(onClick = {
                                showRecordAudioRationale = false
                                requestRecordAudioPermission.launch(Manifest.permission.RECORD_AUDIO)
                            }) { Text("Continue") }
                        },
                        dismissButton = {
                            TextButton(onClick = { showRecordAudioRationale = false }) {
                                Text("Not now")
                            }
                        }
                    )
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleShareIntent(intent)
        handleTileActionIntent(intent)
    }

    /**
     * Handles the launch intent [CastTileService] sends when the user taps the Quick Settings
     * tile while not already casting (see CastTileService.onClick's doc — a QS tile cannot
     * surface the MediaProjection consent dialog itself, only an Activity can). Triggers the
     * same [requestScreenCapture] flow a manual "Start capturing" button would.
     */
    private fun handleTileActionIntent(intent: Intent?) {
        if (intent?.getStringExtra(CastTileService.EXTRA_ACTION) == CastTileService.ACTION_START_CAPTURE) {
            requestScreenCapture()
        }
    }

    /**
     * MainActivity declares android:configChanges="orientation|screenSize|screenLayout" in the
     * manifest so the Activity (and its capture-pipeline references) survive rotation instead of
     * being destroyed/recreated. We forward the new display metrics into CaptureViewModel, which
     * delegates to MediaProjectionCapture.onConfigurationChanged() to reconfigure the
     * VirtualDisplay and recreate the hardware encoder's input surface at the new dimensions —
     * otherwise mid-capture rotation would leave stale buffer dimensions (stretched/cropped
     * frames).
     */
    override fun onConfigurationChanged(newConfig: android.content.res.Configuration) {
        super.onConfigurationChanged(newConfig)
        val metrics = resources.displayMetrics
        val config = CaptureConfig(
            widthPx = metrics.widthPixels,
            heightPx = metrics.heightPixels,
            densityDpi = metrics.densityDpi
        )
        captureViewModel.onConfigurationChanged(config)
    }

    /**
     * Lifecycle wiring for the Phase 7 WebRTC cast session (spec requirement: "handle
     * Android-specific lifecycle: pause/resume cast on activity lifecycle changes"). Delegates to
     * CastViewModel, which fans out to CastSender/CastReceiver — see their onActivityPaused/
     * onActivityResumed doc comments for why sender and receiver behave differently here (sender
     * keeps casting via the Phase 5 foreground service regardless of this Activity's visibility;
     * receiver disables the remote video track while backgrounded since there's no render
     * surface consuming it).
     */
    override fun onPause() {
        super.onPause()
        castViewModel.onActivityPaused()
    }

    override fun onResume() {
        super.onResume()
        castViewModel.onActivityResumed()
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

/**
 * Shared rendering for the CAST/CAST_RECEIVER/DEVICES branch of [MainActivity]'s screen switcher.
 * Used by both the expanded two-pane layout (right pane) and the compact single-pane layout —
 * previously duplicated inline in both branches of `onCreate`'s `setContent` block.
 */
@Composable
private fun ScreenContent(
    screen: Screen,
    deviceRegistry: DeviceRegistry,
    castViewModel: CastViewModel,
    frameWidth: Int,
    frameHeight: Int,
    onNavigateBack: () -> Unit,
    onNavigateToReceiver: () -> Unit,
    onNavigateBackFromReceiver: () -> Unit,
    onPickSubtitleFile: () -> Unit,
    onRequestRecordAudio: () -> Unit
) {
    when (screen) {
        Screen.CAST -> CastScreen(
            localDeviceId = deviceRegistry.localDeviceId,
            frameWidth = frameWidth,
            frameHeight = frameHeight,
            onNavigateBack = onNavigateBack,
            onNavigateToReceiver = onNavigateToReceiver,
            onPickSubtitleFile = onPickSubtitleFile,
            onRequestRecordAudio = onRequestRecordAudio
        )
        Screen.CAST_RECEIVER -> {
            // Start the WebRTC receiver session when this screen enters composition, and tear it
            // down (signaling connection, peer connection, data channel) when it leaves
            // composition for ANY reason — back to CAST via onNavigateBack, or any future
            // navigation path that removes CAST_RECEIVER from the tree.
            DisposableEffect(Unit) {
                castViewModel.startListening(deviceRegistry.localDeviceId)
                onDispose {
                    castViewModel.stopListening()
                }
            }
            CastReceiverScreen(
                onNavigateBack = onNavigateBackFromReceiver
            )
        }
        Screen.DEVICES -> {
            // Empty-state placeholder prompting device selection — used only by the expanded
            // layout's right pane (the left pane already shows the device list there), so this
            // simply waits for the user to tap into Cast.
            Surface(modifier = Modifier.fillMaxSize()) {
                Text(
                    text = "Select Cast from the device list to get started",
                    modifier = Modifier.fillMaxSize()
                )
            }
        }
    }
}
