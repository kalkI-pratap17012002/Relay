package com.relay.android.feature.subtitles

import java.io.InputStream
import javax.inject.Inject

/**
 * Parses SRT and WebVTT subtitle files into [SubtitleCueModel] lists for the "load a subtitle
 * file and transmit pre-timed cues" flow (as opposed to live speech-to-text generation).
 *
 * Format is detected by content sniffing: a WebVTT file's first non-blank line is the literal
 * "WEBVTT" header (https://www.w3.org/TR/webvtt1/); anything else is assumed to be SRT.
 */
class SubtitleFileLoader @Inject constructor() {

    fun parse(input: InputStream, language: String = "und"): List<SubtitleCueModel> {
        val text = input.bufferedReader().readText()
        if (text.isBlank()) return emptyList()
        return if (text.trimStart().startsWith("WEBVTT")) parseVtt(text, language) else parseSrt(text, language)
    }

    // SRT format:
    // 1
    // 00:00:01,000 --> 00:00:04,000
    // Subtitle text here
    // (blank line between cues)
    private val srtTimeRegex =
        Regex("""(\d{2}):(\d{2}):(\d{2}),(\d{3})\s*-->\s*(\d{2}):(\d{2}):(\d{2}),(\d{3})""")

    private fun parseSrt(content: String, language: String): List<SubtitleCueModel> {
        val cues = mutableListOf<SubtitleCueModel>()
        val blocks = content.split(Regex("\\r?\\n\\r?\\n"))
        for (block in blocks) {
            val lines = block.trim().lines()
            if (lines.isEmpty()) continue
            val timeLineIndex = lines.indexOfFirst { srtTimeRegex.containsMatchIn(it) }
            if (timeLineIndex == -1) continue
            val match = srtTimeRegex.find(lines[timeLineIndex]) ?: continue
            val (h1, m1, s1, ms1, h2, m2, s2, ms2) = match.destructured
            val start = toMillis(h1, m1, s1, ms1)
            val end = toMillis(h2, m2, s2, ms2)
            val text = lines.drop(timeLineIndex + 1).joinToString("\n").trim()
            if (text.isNotEmpty()) cues.add(SubtitleCueModel(start, end, text, language))
        }
        return cues
    }

    // WebVTT timing lines use "." instead of "," for milliseconds, and may omit the hours
    // component (e.g. "00:01.000 --> 00:04.000" is valid WebVTT shorthand, unlike SRT which is
    // always HH:MM:SS,mmm). Hours are optional+captured separately so both forms match the same
    // regex. The timing line may also carry cue settings after the end timestamp (e.g.
    // "align:start line:0") — those are simply not captured by this regex since we only look at
    // the matched timestamp groups, so trailing settings text is implicitly ignored.
    private val vttTimeRegex = Regex(
        """(?:(\d{2}):)?(\d{2}):(\d{2})\.(\d{3})\s*-->\s*(?:(\d{2}):)?(\d{2}):(\d{2})\.(\d{3})"""
    )

    private fun parseVtt(content: String, language: String): List<SubtitleCueModel> {
        val cues = mutableListOf<SubtitleCueModel>()
        val blocks = content.split(Regex("\\r?\\n\\r?\\n"))
        for (block in blocks) {
            val lines = block.trim().lines()
            if (lines.isEmpty()) continue
            val timeLineIndex = lines.indexOfFirst { vttTimeRegex.containsMatchIn(it) }
            if (timeLineIndex == -1) continue
            val match = vttTimeRegex.find(lines[timeLineIndex]) ?: continue
            val (h1, m1, s1, ms1, h2, m2, s2, ms2) = match.destructured
            val start = toMillis(h1.ifEmpty { "00" }, m1, s1, ms1)
            val end = toMillis(h2.ifEmpty { "00" }, m2, s2, ms2)
            val text = lines.drop(timeLineIndex + 1).joinToString("\n").trim()
            if (text.isNotEmpty()) cues.add(SubtitleCueModel(start, end, text, language))
        }
        return cues
    }

    private fun toMillis(h: String, m: String, s: String, ms: String): Long =
        h.toLong() * 3_600_000 + m.toLong() * 60_000 + s.toLong() * 1000 + ms.toLong()
}
