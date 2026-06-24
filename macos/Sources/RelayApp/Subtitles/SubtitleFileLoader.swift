import Foundation
import RelayShared

struct SubtitleCue: Identifiable, Codable, Sendable {
    let id: String
    let startTimeMs: UInt64
    let endTimeMs: UInt64
    let text: String
    let language: String

    init(id: String = UUID().uuidString, startTimeMs: UInt64, endTimeMs: UInt64, text: String, language: String = "en") {
        self.id = id
        self.startTimeMs = startTimeMs
        self.endTimeMs = endTimeMs
        self.text = text
        self.language = language
    }

    var startTimeFormatted: String {
        Self.formatTimestamp(ms: startTimeMs)
    }

    var endTimeFormatted: String {
        Self.formatTimestamp(ms: endTimeMs)
    }

    var durationMs: UInt64 {
        endTimeMs - startTimeMs
    }

    var startTime: TimeInterval { Double(startTimeMs) / 1000.0 }
    var endTime: TimeInterval { Double(endTimeMs) / 1000.0 }
    var duration: TimeInterval { Double(durationMs) / 1000.0 }

    // Wire format is the shared Protobuf SubtitleCue (binary), not JSON — every platform
    // must use the same encoding on the data channel for cross-platform compatibility.
    func toTransportData() -> Data? {
        var proto = Relay_SubtitleCue()
        proto.startTimeMs = startTimeMs
        proto.endTimeMs = endTimeMs
        proto.text = text
        proto.language = language
        return try? proto.serializedData()
    }

    static func fromTransportData(_ data: Data) -> SubtitleCue? {
        guard let proto = try? Relay_SubtitleCue(serializedBytes: data) else { return nil }
        return SubtitleCue(
            startTimeMs: proto.startTimeMs,
            endTimeMs: proto.endTimeMs,
            text: proto.text,
            language: proto.language.isEmpty ? "en" : proto.language
        )
    }

    static func formatTimestamp(ms: UInt64) -> String {
        let totalSeconds = ms / 1000
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        let milliseconds = ms % 1000
        return String(format: "%02d:%02d:%02d.%03d", hours, minutes, seconds, milliseconds)
    }
}

enum SubtitleFormat: String, CaseIterable, Sendable {
    case srt = "srt"
    case vtt = "vtt"

    static func detect(from url: URL) -> SubtitleFormat? {
        switch url.pathExtension.lowercased() {
        case "srt": return .srt
        case "vtt", "webvtt": return .vtt
        default: return nil
        }
    }
}

enum SubtitleError: Error, LocalizedError {
    case unsupportedFormat(String)
    case parseError(String)
    case fileNotFound(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let ext): return "Unsupported subtitle format: \(ext)"
        case .parseError(let detail): return "Failed to parse subtitles: \(detail)"
        case .fileNotFound(let path): return "Subtitle file not found: \(path)"
        }
    }
}

final class SubtitleFileLoader: Sendable {

    func load(from url: URL) throws -> [SubtitleCue] {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw SubtitleError.fileNotFound(url.path)
        }

        guard let format = SubtitleFormat.detect(from: url) else {
            throw SubtitleError.unsupportedFormat(url.pathExtension)
        }

        let content = try String(contentsOf: url, encoding: .utf8)

        switch format {
        case .srt: return try parseSRT(content)
        case .vtt: return try parseVTT(content)
        }
    }

    // MARK: - SRT Parser

    func parseSRT(_ content: String) throws -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        let blocks = content.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        for block in blocks {
            let lines = block.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

            guard lines.count >= 3 else { continue }

            // Skip the index line (lines[0])
            let timeLine = lines[1]
            let textLines = Array(lines[2...])
            let text = textLines.joined(separator: "\n")

            guard let (start, end) = parseSRTTimeLine(timeLine) else { continue }

            cues.append(SubtitleCue(startTimeMs: start, endTimeMs: end, text: stripHTMLTags(text)))
        }

        return cues
    }

    private func parseSRTTimeLine(_ line: String) -> (UInt64, UInt64)? {
        let parts = line.components(separatedBy: " --> ")
        guard parts.count == 2 else { return nil }

        guard let start = parseSRTTimestamp(parts[0].trimmingCharacters(in: .whitespaces)),
              let end = parseSRTTimestamp(parts[1].trimmingCharacters(in: .whitespaces)) else {
            return nil
        }

        return (start, end)
    }

    private func parseSRTTimestamp(_ stamp: String) -> UInt64? {
        // Format: HH:MM:SS,mmm
        let normalized = stamp.replacingOccurrences(of: ",", with: ".")
        return parseTimestamp(normalized)
    }

    // MARK: - VTT Parser

    func parseVTT(_ content: String) throws -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        var lines = content.components(separatedBy: .newlines)

        // Skip WEBVTT header
        guard let firstLine = lines.first?.trimmingCharacters(in: .whitespacesAndNewlines),
              firstLine.hasPrefix("WEBVTT") else {
            throw SubtitleError.parseError("Missing WEBVTT header")
        }

        lines.removeFirst()

        // Skip header metadata until first blank line
        while let line = lines.first {
            lines.removeFirst()
            if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { break }
        }

        // Parse cue blocks
        var currentTimeLine: String?
        var currentTextLines: [String] = []

        func flushCue() {
            guard let timeLine = currentTimeLine, !currentTextLines.isEmpty else {
                currentTimeLine = nil
                currentTextLines = []
                return
            }

            if let (start, end) = parseVTTTimeLine(timeLine) {
                let text = currentTextLines.joined(separator: "\n")
                cues.append(SubtitleCue(startTimeMs: start, endTimeMs: end, text: stripHTMLTags(text)))
            }

            currentTimeLine = nil
            currentTextLines = []
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)

            if trimmed.isEmpty {
                flushCue()
                continue
            }

            if trimmed.contains(" --> ") {
                currentTimeLine = trimmed
                currentTextLines = []
            } else if currentTimeLine != nil {
                currentTextLines.append(trimmed)
            }
            // Else: cue identifier line, skip
        }

        flushCue()
        return cues
    }

    private func parseVTTTimeLine(_ line: String) -> (UInt64, UInt64)? {
        let parts = line.components(separatedBy: " --> ")
        guard parts.count == 2 else { return nil }

        let startPart = parts[0].trimmingCharacters(in: .whitespaces)
        // Remove position/alignment settings from end timestamp
        let endRaw = parts[1].trimmingCharacters(in: .whitespaces)
        let endPart = endRaw.components(separatedBy: " ").first ?? endRaw

        guard let start = parseTimestamp(startPart),
              let end = parseTimestamp(endPart) else {
            return nil
        }

        return (start, end)
    }

    // MARK: - Common

    private func parseTimestamp(_ stamp: String) -> UInt64? {
        // Supports HH:MM:SS.mmm and MM:SS.mmm
        let parts = stamp.components(separatedBy: ":")
        guard parts.count >= 2 else { return nil }

        let hours: UInt64
        let minutes: UInt64
        let secondsPart: String

        if parts.count == 3 {
            hours = UInt64(parts[0]) ?? 0
            minutes = UInt64(parts[1]) ?? 0
            secondsPart = parts[2]
        } else {
            hours = 0
            minutes = UInt64(parts[0]) ?? 0
            secondsPart = parts[1]
        }

        let secParts = secondsPart.components(separatedBy: ".")
        let seconds = UInt64(secParts[0]) ?? 0
        let ms: UInt64
        if secParts.count > 1 {
            let msStr = secParts[1].padding(toLength: 3, withPad: "0", startingAt: 0)
            ms = UInt64(String(msStr.prefix(3))) ?? 0
        } else {
            ms = 0
        }

        return hours * 3600000 + minutes * 60000 + seconds * 1000 + ms
    }

    private func stripHTMLTags(_ text: String) -> String {
        text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
    }
}
