package com.relay.android.feature.subtitles

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import javax.inject.Inject
import javax.inject.Singleton

/**
 * Wires [SpeechTranscriber] live results into [CueTransport] and out to a transport sink (in
 * practice `CastSender.sendSubtitleCueBytes`) supplied by the caller.
 *
 * The collecting coroutine runs on a [CoroutineScope] passed in by [startGenerating] rather than
 * an internally-created one: this class is a singleton with no lifecycle of its own, so owning an
 * unscoped `CoroutineScope(...)` field here would leak across cast sessions (nothing would ever
 * cancel it except this object being garbage collected, which a Hilt singleton never is). The
 * caller — typically `CastViewModel`, which already owns `viewModelScope` and is torn down with
 * the screen — is in a much better position to bound this work's lifetime. The returned [Job] is
 * also handed back so the caller can cancel just the collection independent of the rest of its
 * scope if needed.
 */
@Singleton
class LiveCaptionPipeline @Inject constructor(
    private val transcriber: SpeechTranscriber,
    private val cueTransport: CueTransport
) {
    /**
     * Starts live transcription and, for every FINAL transcription result, encodes it as a
     * [SubtitleCueModel] and invokes [onCueReady] with the encoded proto bytes ready to send over
     * the data channel. Non-final (partial) results are not forwarded — only committed utterances
     * become cues sent to the remote receiver.
     *
     * [SpeechTranscriber.start] must be called from the main thread (see its class doc) —
     * [startGenerating] must therefore also be invoked from the main thread (e.g. from a
     * ViewModel method called by Activity/Compose UI code, which is already main-thread).
     *
     * Cue end time is a fixed +3000ms heuristic from when the result arrived — there's no real
     * speech-segment boundary detection here, just "assume each finalized utterance is shown for
     * 3 seconds." Real prosody-based timing refinement is a future enhancement, not implemented.
     */
    fun startGenerating(scope: CoroutineScope, language: String, onCueReady: (ByteArray) -> Unit): Job {
        // SpeechTranscriber.start() no-ops if a recognizer session is already running, which
        // would silently drop a language change if startGenerating() is called again while a
        // previous session (possibly with a different language) is still active. Stop any
        // previous session first so a language switch actually takes effect; stopping a
        // not-yet-started transcriber is already a safe no-op (see SpeechTranscriber.stop()).
        transcriber.stop()
        transcriber.start(language)
        return scope.launch {
            transcriber.results.collect { result ->
                if (result.isFinal) {
                    val cue = SubtitleCueModel(
                        startTimeMs = result.timestampMillis,
                        endTimeMs = result.timestampMillis + DEFAULT_CUE_DURATION_MS,
                        text = result.text,
                        language = language
                    )
                    onCueReady(cueTransport.encode(cue))
                }
            }
        }
    }

    /** Must be called from the main thread — delegates to [SpeechTranscriber.stop]. */
    fun stop() {
        transcriber.stop()
    }

    private companion object {
        const val DEFAULT_CUE_DURATION_MS = 3000L
    }
}
