package com.relay.android.feature.subtitles

import io.mockk.every
import io.mockk.mockk
import io.mockk.verify
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * [SpeechTranscriber] itself wraps the real Android `android.speech.SpeechRecognizer` system
 * service, which is unavailable in plain JVM unit tests (no real speech-recognition service,
 * no Looper-backed main thread) — the same category of platform-API limitation already
 * documented for `KeyManager`'s AndroidKeyStore dependency elsewhere in this codebase. This test
 * therefore mocks [SpeechTranscriber] entirely and only exercises [LiveCaptionPipeline]'s own
 * wiring logic (start() is called, final results become cues, non-final results are dropped).
 */
@OptIn(ExperimentalCoroutinesApi::class)
class LiveCaptionPipelineTest {

    @Test
    fun `startGenerating starts the transcriber with the given language`() = runTest {
        val transcriber = mockk<SpeechTranscriber>(relaxed = true)
        val resultsFlow = MutableSharedFlow<TranscriptionResult>()
        every { transcriber.results } returns resultsFlow

        val cueTransport = CueTransport()
        val pipeline = LiveCaptionPipeline(transcriber, cueTransport)

        val job = pipeline.startGenerating(scope = this, language = "fr-FR") { }
        verify { transcriber.start("fr-FR") }
        job.cancel()
    }

    @Test
    fun `final transcription result invokes onCueReady with encoded cue bytes`() = runTest {
        val transcriber = mockk<SpeechTranscriber>(relaxed = true)
        val resultsFlow = MutableSharedFlow<TranscriptionResult>()
        every { transcriber.results } returns resultsFlow

        val cueTransport = CueTransport()
        val pipeline = LiveCaptionPipeline(transcriber, cueTransport)

        var receivedBytes: ByteArray? = null
        val job = pipeline.startGenerating(scope = this, language = "en-US") { bytes ->
            receivedBytes = bytes
        }
        // Let the launched collector actually start collecting before emitting — `launch` only
        // schedules the coroutine, it doesn't run it synchronously.
        testScheduler.runCurrent()

        val result = TranscriptionResult(text = "hello world", isFinal = true, timestampMillis = 1_000L)
        resultsFlow.emit(result)

        val expectedCue = SubtitleCueModel(
            startTimeMs = 1_000L,
            endTimeMs = 4_000L,
            text = "hello world",
            language = "en-US"
        )
        val expectedBytes = cueTransport.encode(expectedCue)

        assertArrayEquals(expectedBytes, receivedBytes)
        job.cancel()
    }

    @Test
    fun `non-final transcription result does not invoke onCueReady`() = runTest {
        val transcriber = mockk<SpeechTranscriber>(relaxed = true)
        val resultsFlow = MutableSharedFlow<TranscriptionResult>()
        every { transcriber.results } returns resultsFlow

        val cueTransport = CueTransport()
        val pipeline = LiveCaptionPipeline(transcriber, cueTransport)

        var callbackInvoked = false
        val job = pipeline.startGenerating(scope = this, language = "en-US") { _ ->
            callbackInvoked = true
        }
        testScheduler.runCurrent()

        resultsFlow.emit(TranscriptionResult(text = "partial...", isFinal = false, timestampMillis = 500L))

        assertTrue(!callbackInvoked)
        job.cancel()
    }

    @Test
    fun `stop delegates to transcriber stop`() {
        val transcriber = mockk<SpeechTranscriber>(relaxed = true)
        val cueTransport = CueTransport()
        val pipeline = LiveCaptionPipeline(transcriber, cueTransport)

        pipeline.stop()

        verify { transcriber.stop() }
    }
}
