package com.relay.android.feature.subtitles

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream

class SubtitleFileLoaderTest {

    private val loader = SubtitleFileLoader()

    private fun stream(text: String) = ByteArrayInputStream(text.toByteArray())

    @Test
    fun `parses SRT cues with exact timing and text`() {
        val srt = """
            1
            00:00:01,000 --> 00:00:04,000
            Hello there.

            2
            00:00:05,500 --> 00:00:07,250
            How are you?

            3
            00:01:02,010 --> 00:01:05,999
            Goodbye.
        """.trimIndent()

        val cues = loader.parse(stream(srt))

        assertEquals(3, cues.size)

        assertEquals(1000L, cues[0].startTimeMs)
        assertEquals(4000L, cues[0].endTimeMs)
        assertEquals("Hello there.", cues[0].text)

        assertEquals(5500L, cues[1].startTimeMs)
        assertEquals(7250L, cues[1].endTimeMs)
        assertEquals("How are you?", cues[1].text)

        assertEquals(62010L, cues[2].startTimeMs)
        assertEquals(65999L, cues[2].endTimeMs)
        assertEquals("Goodbye.", cues[2].text)
    }

    @Test
    fun `parses WebVTT cues with exact timing and text`() {
        val vtt = """
            WEBVTT

            00:00:01.000 --> 00:00:04.000
            Hello there.

            00:00:05.500 --> 00:00:07.250 align:start line:0
            How are you?
        """.trimIndent()

        val cues = loader.parse(vtt.byteInputStream())

        assertEquals(2, cues.size)
        assertEquals(1000L, cues[0].startTimeMs)
        assertEquals(4000L, cues[0].endTimeMs)
        assertEquals("Hello there.", cues[0].text)

        assertEquals(5500L, cues[1].startTimeMs)
        assertEquals(7250L, cues[1].endTimeMs)
        assertEquals("How are you?", cues[1].text)
    }

    @Test
    fun `parses WebVTT no-hours shorthand timing`() {
        val vtt = """
            WEBVTT

            00:01.000 --> 00:04.500
            Short form timing.
        """.trimIndent()

        val cues = loader.parse(vtt.byteInputStream())

        assertEquals(1, cues.size)
        assertEquals(1000L, cues[0].startTimeMs)
        assertEquals(4500L, cues[0].endTimeMs)
        assertEquals("Short form timing.", cues[0].text)
    }

    @Test
    fun `multi-line cue text within a single block is preserved joined with newline`() {
        val srt = """
            1
            00:00:01,000 --> 00:00:04,000
            Line one
            Line two
        """.trimIndent()

        val cues = loader.parse(stream(srt))

        assertEquals(1, cues.size)
        assertEquals("Line one\nLine two", cues[0].text)
    }

    @Test
    fun `malformed input returns empty list without throwing`() {
        val garbage = "this is not a subtitle file at all\njust some random text\n\nwith no timing lines"
        val cues = loader.parse(stream(garbage))
        assertTrue(cues.isEmpty())
    }

    @Test
    fun `empty input returns empty list without throwing`() {
        val cues = loader.parse(stream(""))
        assertTrue(cues.isEmpty())
    }

    @Test
    fun `format auto-detection picks SRT parser for non-WEBVTT content`() {
        val srt = """
            1
            00:00:01,000 --> 00:00:02,000
            SRT text
        """.trimIndent()

        val cues = loader.parse(stream(srt), language = "en")
        assertEquals(1, cues.size)
        assertEquals("en", cues[0].language)
        assertEquals("SRT text", cues[0].text)
    }

    @Test
    fun `format auto-detection picks WebVTT parser when WEBVTT header present`() {
        val vtt = """
            WEBVTT

            00:00:01.000 --> 00:00:02.000
            VTT text
        """.trimIndent()

        val cues = loader.parse(stream(vtt), language = "fr")
        assertEquals(1, cues.size)
        assertEquals("fr", cues[0].language)
        assertEquals("VTT text", cues[0].text)
    }
}
