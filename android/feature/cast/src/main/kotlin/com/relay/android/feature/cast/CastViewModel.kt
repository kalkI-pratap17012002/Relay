package com.relay.android.feature.cast

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.relay.android.feature.subtitles.CueTransport
import com.relay.android.feature.subtitles.LiveCaptionPipeline
import com.relay.android.feature.subtitles.SubtitleCueModel
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import org.webrtc.EglBase
import org.webrtc.VideoTrack
import javax.inject.Inject

/** Default signaling port; there is no real signaling server in this repo (see CastSender's class
 * doc) — this only determines the URL CastSender/CastReceiver attempt to dial. */
private const val DEFAULT_SIGNALING_PORT = 9090

@HiltViewModel
class CastViewModel @Inject constructor(
    private val castSender: CastSender,
    private val castReceiver: CastReceiver,
    private val webRtcClient: WebRtcClient,
    private val liveCaptionPipeline: LiveCaptionPipeline,
    private val cueTransport: CueTransport
) : ViewModel() {
    val senderState: StateFlow<CastSessionState> = castSender.state
    val receiverState: StateFlow<CastSessionState> = castReceiver.state
    val remoteVideoTrack: StateFlow<VideoTrack?> = castReceiver.remoteVideoTrack

    private var liveCaptionJob: Job? = null
    private var pretimedCueJob: Job? = null

    /**
     * What text should be shown right now by [com.relay.android.ui.CaptionOverlay] on the
     * receiver side. This is a simplification, not frame-accurate sync: rather than continuously
     * comparing each received cue's [SubtitleCueModel.startTimeMs]/[SubtitleCueModel.endTimeMs]
     * window against wall-clock time (which would require clock sync between sender and receiver
     * that doesn't exist in this protocol), we just show each newly-arrived cue's text for its
     * own (endTimeMs - startTimeMs) duration, then clear it. A cue that arrives while a previous
     * one is still "showing" simply replaces it immediately.
     */
    private val _currentCaptionText = MutableStateFlow<String?>(null)
    val currentCaptionText: StateFlow<String?> = _currentCaptionText
    private var captionClearJob: Job? = null

    init {
        viewModelScope.launch {
            castReceiver.incomingSubtitleBytes.collect { bytes ->
                val cue = cueTransport.decode(bytes) ?: return@collect
                showCueForDuration(cue)
            }
        }
    }

    private fun showCueForDuration(cue: SubtitleCueModel) {
        captionClearJob?.cancel()
        _currentCaptionText.value = cue.text
        val durationMs = (cue.endTimeMs - cue.startTimeMs).coerceAtLeast(0L)
        captionClearJob = viewModelScope.launch {
            delay(durationMs)
            _currentCaptionText.value = null
        }
    }

    fun startCast(targetDeviceId: String, targetHost: String, localDeviceId: String, frameWidth: Int, frameHeight: Int) {
        val signalingUrl = "ws://$targetHost:$DEFAULT_SIGNALING_PORT/signal"
        castSender.startCast(targetDeviceId, signalingUrl, localDeviceId, frameWidth, frameHeight)
    }

    fun stopCast() {
        stopLiveCaptioning()
        castSender.stopCast()
    }

    fun startListening(localDeviceId: String) {
        castReceiver.startListening("ws://0.0.0.0:$DEFAULT_SIGNALING_PORT/signal", localDeviceId)
    }

    fun stopListening() = castReceiver.stopListening()

    /**
     * Starts live speech-to-text captioning on the sender side: [LiveCaptionPipeline] drives
     * [com.relay.android.feature.subtitles.SpeechTranscriber], and every finalized utterance is
     * encoded and pushed out over the "relay-subtitles" data channel via
     * [CastSender.sendSubtitleCueBytes]. Must be called from the main thread (SpeechRecognizer
     * requirement — `viewModelScope` callers from Activity/Compose UI code already satisfy this).
     */
    fun startLiveCaptioning(language: String = "en-US") {
        liveCaptionJob?.cancel()
        liveCaptionJob = liveCaptionPipeline.startGenerating(viewModelScope, language) { bytes ->
            castSender.sendSubtitleCueBytes(bytes)
        }
    }

    fun stopLiveCaptioning() {
        liveCaptionJob?.cancel()
        liveCaptionJob = null
        liveCaptionPipeline.stop()
    }

    /**
     * Transmits a list of pre-timed cues (e.g. parsed from an SRT/VTT file by
     * [com.relay.android.feature.subtitles.SubtitleFileLoader]) instead of live transcription.
     * Cues are sent in order, each delayed relative to the previous cue's start time so they
     * arrive roughly in sync with file-authored timing — there is no actual playback position to
     * synchronize against (the cast video stream has no shared clock with these timestamps), so
     * this assumes cue transmission starts at "time zero" of the subtitle file's own timeline.
     */
    fun sendPretimedCues(cues: List<SubtitleCueModel>) {
        pretimedCueJob?.cancel()
        pretimedCueJob = viewModelScope.launch {
            var previousStart = 0L
            for (cue in cues.sortedBy { it.startTimeMs }) {
                val waitMs = (cue.startTimeMs - previousStart).coerceAtLeast(0L)
                delay(waitMs)
                castSender.sendSubtitleCueBytes(cueTransport.encode(cue))
                previousStart = cue.startTimeMs
            }
        }
    }

    /** Shared [EglBase.Context] for initializing a [org.webrtc.SurfaceViewRenderer] that displays
     * [remoteVideoTrack]. Delegates to [WebRtcClient] since that's the single owner of the
     * underlying [EglBase] instance shared by the [androidx.hilt] PeerConnectionFactory. */
    fun eglBaseContext(): EglBase.Context? = webRtcClient.eglBaseContext()

    /** Activity lifecycle hooks (spec requirement, Phase 7) — delegate to whichever side of the
     * cast session is currently active. Both no-op safely if their respective session isn't
     * running (CastSender/CastReceiver methods are null-safe on their internal state). */
    fun onActivityPaused() {
        castSender.onActivityPaused()
        castReceiver.onActivityPaused()
    }

    fun onActivityResumed() {
        castSender.onActivityResumed()
        castReceiver.onActivityResumed()
    }

    override fun onCleared() {
        stopLiveCaptioning()
        pretimedCueJob?.cancel()
        castSender.stopCast()
        castReceiver.stopListening()
    }
}
