import Foundation

public enum SubtitleFormat: String, Sendable, CaseIterable {
    case srt
    case vtt

    public var fileExtension: String { rawValue }

    public static func detect(from filename: String) -> SubtitleFormat? {
        let ext = (filename as NSString).pathExtension.lowercased()
        return SubtitleFormat(rawValue: ext)
    }
}

public final class SubtitleFileLoader: Sendable {

    public init() {}

    public func load(from url: URL) throws -> SubtitleTrack {
        let data = try Data(contentsOf: url)
        guard let content = String(data: data, encoding: .utf8) else {
            throw SubtitleLoadError.invalidEncoding
        }

        let filename = url.lastPathComponent
        guard let format = SubtitleFormat.detect(from: filename) else {
            throw SubtitleLoadError.unsupportedFormat(filename)
        }

        let cues: [SubtitleCue]
        switch format {
        case .srt:
            cues = try parseSRT(content)
        case .vtt:
            cues = try parseVTT(content)
        }

        return SubtitleTrack(
            name: filename,
            language: nil,
            cues: cues,
            source: .file
        )
    }

    public func loadFromString(_ content: String, format: SubtitleFormat, name: String = "Untitled") throws -> SubtitleTrack {
        let cues: [SubtitleCue]
        switch format {
        case .srt:
            cues = try parseSRT(content)
        case .vtt:
            cues = try parseVTT(content)
        }
        return SubtitleTrack(name: name, cues: cues, source: .file)
    }

    // MARK: - SRT Parser

    private func parseSRT(_ content: String) throws -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        let blocks = content.components(separatedBy: "\n\n")

        for block in blocks {
            let lines = block.trimmingCharacters(in: .whitespacesAndNewlines)
                .components(separatedBy: "\n")
            guard lines.count >= 3 else { continue }

            let timeLine = lines[1]
            let textLines = Array(lines[2...])
            let text = textLines.joined(separator: "\n")
                .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)

            guard let (start, end) = parseSRTTimeLine(timeLine) else { continue }

            cues.append(SubtitleCue(
                startTime: start,
                endTime: end,
                text: text.trimmingCharacters(in: .whitespacesAndNewlines)
            ))
        }

        guard !cues.isEmpty else { throw SubtitleLoadError.noCuesFound }
        return cues
    }

    private func parseSRTTimeLine(_ line: String) -> (TimeInterval, TimeInterval)? {
        let parts = line.components(separatedBy: " --> ")
        guard parts.count == 2 else { return nil }
        guard let start = parseSRTTime(parts[0].trimmingCharacters(in: .whitespaces)),
              let end = parseSRTTime(parts[1].trimmingCharacters(in: .whitespaces)) else { return nil }
        return (start, end)
    }

    private func parseSRTTime(_ str: String) -> TimeInterval? {
        // Format: HH:MM:SS,mmm or HH:MM:SS.mmm
        let normalized = str.replacingOccurrences(of: ",", with: ".")
        let parts = normalized.components(separatedBy: ":")
        guard parts.count == 3 else { return nil }

        guard let hours = Double(parts[0]),
              let minutes = Double(parts[1]),
              let seconds = Double(parts[2]) else { return nil }

        return hours * 3600 + minutes * 60 + seconds
    }

    // MARK: - VTT Parser

    private func parseVTT(_ content: String) throws -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        let lines = content.components(separatedBy: "\n")

        guard lines.first?.contains("WEBVTT") == true else {
            throw SubtitleLoadError.invalidVTTHeader
        }

        var i = 1
        while i < lines.count {
            // Skip empty lines and NOTE blocks
            if lines[i].trimmingCharacters(in: .whitespaces).isEmpty || lines[i].hasPrefix("NOTE") {
                i += 1
                continue
            }

            // Look for a timestamp line
            if lines[i].contains("-->") {
                guard let (start, end) = parseVTTTimeLine(lines[i]) else {
                    i += 1
                    continue
                }

                var textLines: [String] = []
                i += 1
                while i < lines.count && !lines[i].trimmingCharacters(in: .whitespaces).isEmpty {
                    textLines.append(lines[i])
                    i += 1
                }

                let text = textLines.joined(separator: "\n")
                    .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)

                if !text.isEmpty {
                    cues.append(SubtitleCue(startTime: start, endTime: end, text: text))
                }
            } else {
                i += 1
            }
        }

        guard !cues.isEmpty else { throw SubtitleLoadError.noCuesFound }
        return cues
    }

    private func parseVTTTimeLine(_ line: String) -> (TimeInterval, TimeInterval)? {
        let parts = line.components(separatedBy: " --> ")
        guard parts.count == 2 else { return nil }
        let endPart = parts[1].components(separatedBy: " ").first ?? parts[1]
        guard let start = parseVTTTime(parts[0].trimmingCharacters(in: .whitespaces)),
              let end = parseVTTTime(endPart.trimmingCharacters(in: .whitespaces)) else { return nil }
        return (start, end)
    }

    private func parseVTTTime(_ str: String) -> TimeInterval? {
        let parts = str.components(separatedBy: ":")
        if parts.count == 3 {
            guard let hours = Double(parts[0]),
                  let minutes = Double(parts[1]),
                  let seconds = Double(parts[2]) else { return nil }
            return hours * 3600 + minutes * 60 + seconds
        } else if parts.count == 2 {
            guard let minutes = Double(parts[0]),
                  let seconds = Double(parts[1]) else { return nil }
            return minutes * 60 + seconds
        }
        return nil
    }
}

public enum SubtitleLoadError: Error, LocalizedError {
    case invalidEncoding
    case unsupportedFormat(String)
    case noCuesFound
    case invalidVTTHeader
    case fileNotFound

    public var errorDescription: String? {
        switch self {
        case .invalidEncoding: return "Invalid text encoding"
        case .unsupportedFormat(let f): return "Unsupported subtitle format: \(f)"
        case .noCuesFound: return "No subtitle cues found in file"
        case .invalidVTTHeader: return "Invalid WebVTT header"
        case .fileNotFound: return "Subtitle file not found"
        }
    }
}
