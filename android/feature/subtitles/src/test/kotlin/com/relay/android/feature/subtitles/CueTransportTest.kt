package com.relay.android.feature.subtitles

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CueTransportTest {

    private val transport = CueTransport()

    @Test
    fun `encode then decode round-trips a cue exactly`() {
        val original = SubtitleCueModel(
            startTimeMs = 12345L,
            endTimeMs = 67890L,
            text = "Hello, world!",
            language = "en-US"
        )

        val bytes = transport.encode(original)
        val decoded = transport.decode(bytes)

        assertEquals(original, decoded)
    }

    @Test
    fun `decode on garbage bytes returns null instead of throwing`() {
        val garbage = byteArrayOf(-1, -2, -3, 127, 0, 5, 9, 9, 9, 9, 9, 9, 9, 9)
        val decoded = transport.decode(garbage)
        assertNull(decoded)
    }

    @Test
    fun `decode on empty byte array does not throw`() {
        val decoded = transport.decode(ByteArray(0))
        // An empty protobuf message is technically valid and decodes to all-default fields,
        // so this should not throw and should produce a cue with default/empty values.
        assertEquals(SubtitleCueModel(0L, 0L, "", ""), decoded)
    }
}
