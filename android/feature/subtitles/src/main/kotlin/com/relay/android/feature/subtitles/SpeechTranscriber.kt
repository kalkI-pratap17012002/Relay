package com.relay.android.feature.subtitles

import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import javax.inject.Inject
import javax.inject.Singleton

private const val TAG = "SpeechTranscriber"

data class TranscriptionResult(val text: String, val isFinal: Boolean, val timestampMillis: Long)

/**
 * Live, on-device (where supported) speech-to-text using the platform [SpeechRecognizer].
 * `RecognizerIntent.EXTRA_PREFER_OFFLINE` requests on-device recognition when the OEM's speech
 * service supports it; if not available the system falls back to whatever recognition service
 * is installed (which may be cloud-backed — outside this app's control, same caveat as any other
 * `SpeechRecognizer` usage on Android).
 *
 * THREADING REQUIREMENT (same category as [com.relay.android.feature.capture.MediaProjectionCapture]'s
 * single-handler-thread requirement): [SpeechRecognizer] MUST be created, and every one of its
 * methods (`startListening`/`stopListening`/`destroy`, and all [RecognitionListener] callbacks)
 * MUST be invoked, from a single thread that has an associated [android.os.Looper] — in practice
 * the main/UI thread. This class does not internally hop to the main thread for you; callers
 * (e.g. a ViewModel driven from `viewModelScope` on `Dispatchers.Main`, or an Activity) are
 * responsible for calling [start]/[stop] from the main thread. Calling from a background
 * coroutine dispatcher (e.g. `Dispatchers.Default`/`Dispatchers.IO`) will throw or silently fail
 * depending on OEM, because there is no `Looper` to dispatch the recognizer's internal Handler
 * messages on. This is a deliberate simplicity choice (documented requirement) over having this
 * class silently re-post everything to `Handler(Looper.getMainLooper())` internally.
 */
@Singleton
class SpeechTranscriber @Inject constructor(
    @ApplicationContext private val context: Context
) {
    private var recognizer: SpeechRecognizer? = null
    private var activeLanguageTag: String = "en-US"

    private val mainHandler = android.os.Handler(android.os.Looper.getMainLooper())

    private val _results = MutableSharedFlow<TranscriptionResult>(extraBufferCapacity = 32)
    val results: SharedFlow<TranscriptionResult> = _results

    /** True while a recognizer session is active (set in [start], cleared in [stop] — including
     * when [stop] is invoked internally after a fatal [RecognitionListener.onError]). Lets callers
     * (e.g. CastViewModel/UI) observe that captioning stopped unexpectedly rather than just going
     * silently quiet. */
    private val _isActive = MutableStateFlow(false)
    val isActive: StateFlow<Boolean> = _isActive

    fun isAvailable(): Boolean = SpeechRecognizer.isRecognitionAvailable(context)

    /** Must be called from the main thread — see class doc. */
    fun start(languageTag: String = "en-US") {
        if (recognizer != null) return
        if (!isAvailable()) return
        activeLanguageTag = languageTag

        val r = SpeechRecognizer.createSpeechRecognizer(context)
        recognizer = r
        r.setRecognitionListener(object : RecognitionListener {
            override fun onResults(results: Bundle) {
                emitFrom(results, isFinal = true)
                // A single ACTION_RECOGNIZE_SPEECH session ends after one utterance — restart
                // immediately so the caller gets continuous, "live" captioning rather than a
                // one-shot transcription.
                restartListening()
            }
            override fun onPartialResults(partialResults: Bundle) {
                emitFrom(partialResults, isFinal = false)
            }
            override fun onError(error: Int) {
                when (error) {
                    SpeechRecognizer.ERROR_NO_MATCH,
                    SpeechRecognizer.ERROR_SPEECH_TIMEOUT,
                    SpeechRecognizer.ERROR_NETWORK_TIMEOUT,
                    SpeechRecognizer.ERROR_NETWORK -> {
                        // Transient — expected during silence/flaky connectivity. Restart
                        // immediately so a quiet stretch doesn't permanently end captioning.
                        restartListening()
                    }
                    SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> {
                        // Transient but can fire in a tight loop on some OEMs — back off briefly.
                        mainHandler.postDelayed({ if (recognizer != null) restartListening() }, 500L)
                    }
                    SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS,
                    SpeechRecognizer.ERROR_CLIENT,
                    SpeechRecognizer.ERROR_AUDIO,
                    SpeechRecognizer.ERROR_SERVER -> {
                        // Permanent/fatal — give up rather than loop forever.
                        android.util.Log.w(TAG, "SpeechRecognizer fatal error code=$error — stopping live captioning")
                        stop()
                    }
                    else -> {
                        android.util.Log.w(TAG, "SpeechRecognizer unknown error code=$error — stopping defensively")
                        stop()
                    }
                }
            }
            override fun onReadyForSpeech(params: Bundle?) {}
            override fun onBeginningOfSpeech() {}
            override fun onRmsChanged(rmsdB: Float) {}
            override fun onBufferReceived(buffer: ByteArray?) {}
            override fun onEndOfSpeech() {}
            override fun onEvent(eventType: Int, params: Bundle?) {}
        })
        r.startListening(buildRecognizerIntent(languageTag))
        _isActive.value = true
    }

    private fun buildRecognizerIntent(languageTag: String): Intent =
        Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, languageTag)
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
        }

    private fun emitFrom(bundle: Bundle, isFinal: Boolean) {
        val matches = bundle.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
        val text = matches?.firstOrNull() ?: return
        if (text.isBlank()) return
        _results.tryEmit(TranscriptionResult(text, isFinal, System.currentTimeMillis()))
    }

    private fun restartListening() {
        // recognizer may have been torn down by a concurrent stop() between the callback firing
        // and this running (both on the main thread, so no real race — but stop() may have run
        // synchronously first if onResults/onError happened to be queued ahead of it).
        recognizer?.startListening(buildRecognizerIntent(activeLanguageTag))
    }

    /** Must be called from the main thread — see class doc. */
    fun stop() {
        recognizer?.stopListening()
        recognizer?.destroy()
        recognizer = null
        _isActive.value = false
    }
}
