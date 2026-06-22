package com.relay.android.ui

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.TopAppBar
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.viewinterop.AndroidView
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.relay.android.feature.cast.CastViewModel
import org.webrtc.SurfaceViewRenderer
import org.webrtc.VideoTrack

/**
 * Renders the RECEIVING side of a screen-cast session: attaches a native [SurfaceViewRenderer] to
 * [CastViewModel.remoteVideoTrack] via Compose's [AndroidView] interop, the standard pattern for
 * hosting a WebRTC video sink in a Compose tree (SurfaceViewRenderer extends SurfaceView, which
 * AndroidView can manage directly).
 *
 * The renderer must be initialized with the same [org.webrtc.EglBase.Context] that
 * [WebRtcClient][com.relay.android.feature.cast.WebRtcClient]'s PeerConnectionFactory used for
 * hardware video decode (see [CastViewModel.eglBaseContext]) — using a different/no EGL context
 * here would either crash or silently fail to render decoded hardware frames.
 *
 * Like the rest of this phase's native WebRTC surface, an AndroidView-wrapped SurfaceViewRenderer
 * cannot be meaningfully exercised in a plain JUnit test (no real Activity/Surface/EGL context
 * available) — getting this to compile and structurally wire the real track -> real sink is the
 * bar for this phase; runtime verification is deferred to a real-device pass, same category as
 * every other device-dependent gap already called out across feature/cast.
 *
 * Resource lifecycle: the [SurfaceViewRenderer] holds native GL/EGL resources that must be
 * released exactly once via [SurfaceViewRenderer.release] when the AndroidView leaves
 * composition ([AndroidView]'s `onRelease`), and the currently-sunk [VideoTrack] must have this
 * renderer removed as a sink before a different (or no) track takes its place — otherwise the old
 * track keeps delivering frames to a renderer no one is showing (stale-sink double-delivery) and,
 * on disposal, the GL surface leaks.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CastReceiverScreen(
    viewModel: CastViewModel = hiltViewModel(),
    onNavigateBack: () -> Unit = {},
    fontSizeSp: Int = 18
) {
    val remoteTrack by viewModel.remoteVideoTrack.collectAsStateWithLifecycle()
    val eglContext = remember { viewModel.eglBaseContext() }
    var sinkedTrack by remember { mutableStateOf<VideoTrack?>(null) }
    val captionText by viewModel.currentCaptionText.collectAsStateWithLifecycle()

    Scaffold(
        topBar = {
            TopAppBar(
                title = {},
                navigationIcon = {
                    IconButton(onClick = onNavigateBack) {
                        Icon(Icons.Default.ArrowBack, contentDescription = "Back to cast screen")
                    }
                }
            )
        }
    ) { padding ->
        Box(modifier = Modifier.fillMaxSize().padding(padding)) {
            AndroidView(
                modifier = Modifier.fillMaxSize(),
                factory = { context ->
                    SurfaceViewRenderer(context).apply {
                        if (eglContext != null) {
                            init(eglContext, null)
                        }
                        setMirror(false)
                    }
                },
                update = { renderer ->
                    if (sinkedTrack !== remoteTrack) {
                        sinkedTrack?.removeSink(renderer)
                        remoteTrack?.addSink(renderer)
                        sinkedTrack = remoteTrack
                    }
                },
                onRelease = { renderer ->
                    sinkedTrack?.removeSink(renderer)
                    sinkedTrack = null
                    renderer.release()
                }
            )

            // Phase 8: live/pre-timed subtitle cues received over the "relay-subtitles" data channel,
            // decoded by CastViewModel and shown for a simple fixed-duration window (see
            // CastViewModel.currentCaptionText doc — not frame-accurate sync). fontSizeSp is
            // threaded through as a parameter (rather than hardcoded at this call site) so a future
            // settings screen can control caption size without touching this file again.
            CaptionOverlay(
                currentCueText = captionText,
                modifier = Modifier.fillMaxSize(),
                fontSizeSp = fontSizeSp
            )
        }
    }
}
