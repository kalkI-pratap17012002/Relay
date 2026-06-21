import Foundation

public struct SubtitleCue: Identifiable, Codable, Sendable {
    public let id: String
    public let startTime: TimeInterval
    public let endTime: TimeInterval
    public let text: String
    public let language: String?

    public init(id: String = UUID().uuidString, startTime: TimeInterval, endTime: TimeInterval, text: String, language: String? = nil) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.text = text
        self.language = language
    }

    public var duration: TimeInterval { endTime - startTime }

    public var startTimeFormatted: String { Self.formatTime(startTime) }
    public var endTimeFormatted: String { Self.formatTime(endTime) }

    public static func formatTime(_ time: TimeInterval) -> String {
        let hours = Int(time) / 3600
        let minutes = (Int(time) % 3600) / 60
        let seconds = Int(time) % 60
        let millis = Int((time.truncatingRemainder(dividingBy: 1)) * 1000)
        return String(format: "%02d:%02d:%02d.%03d", hours, minutes, seconds, millis)
    }

    public func isActive(at time: TimeInterval) -> Bool {
        time >= startTime && time <= endTime
    }

    public func toTransportData() -> Data? {
        let transport = TransportSubtitleCue(
            startTimeMs: UInt64(startTime * 1000),
            endTimeMs: UInt64(endTime * 1000),
            text: text,
            language: language ?? "en"
        )
        return try? JSONEncoder().encode(transport)
    }

    public static func fromTransportData(_ data: Data) -> SubtitleCue? {
        guard let transport = try? JSONDecoder().decode(TransportSubtitleCue.self, from: data) else {
            return nil
        }
        return SubtitleCue(
            startTime: Double(transport.startTimeMs) / 1000.0,
            endTime: Double(transport.endTimeMs) / 1000.0,
            text: transport.text,
            language: transport.language
        )
    }
}

public struct SubtitleTrack: Sendable {
    public let name: String
    public let language: String?
    public let cues: [SubtitleCue]
    public let source: SubtitleSource

    public enum SubtitleSource: String, Sendable {
        case file
        case liveTranscription
        case remote
    }

    public init(name: String, language: String? = nil, cues: [SubtitleCue], source: SubtitleSource) {
        self.name = name
        self.language = language
        self.cues = cues
        self.source = source
    }

    public var duration: TimeInterval {
        cues.last?.endTime ?? 0
    }

    public var cueCount: Int { cues.count }

    public func cues(at time: TimeInterval) -> [SubtitleCue] {
        cues.filter { $0.isActive(at: time) }
    }

    public func cue(at time: TimeInterval) -> SubtitleCue? {
        cues.first { $0.isActive(at: time) }
    }
}

public struct SubtitleSettings: Codable, Sendable {
    public var fontSize: Double
    public var fontWeight: String
    public var textColor: String
    public var backgroundColor: String
    public var backgroundOpacity: Double
    public var position: SubtitlePosition
    public var maxLines: Int

    public enum SubtitlePosition: String, Codable, Sendable, CaseIterable {
        case top
        case bottom
    }

    public static let defaultSettings = SubtitleSettings(
        fontSize: 18,
        fontWeight: "medium",
        textColor: "#FFFFFF",
        backgroundColor: "#000000",
        backgroundOpacity: 0.7,
        position: .bottom,
        maxLines: 2
    )

    public static let largeText = SubtitleSettings(
        fontSize: 24,
        fontWeight: "bold",
        textColor: "#FFFFFF",
        backgroundColor: "#000000",
        backgroundOpacity: 0.8,
        position: .bottom,
        maxLines: 2
    )

    public init(fontSize: Double = 18, fontWeight: String = "medium", textColor: String = "#FFFFFF", backgroundColor: String = "#000000", backgroundOpacity: Double = 0.7, position: SubtitlePosition = .bottom, maxLines: Int = 2) {
        self.fontSize = fontSize
        self.fontWeight = fontWeight
        self.textColor = textColor
        self.backgroundColor = backgroundColor
        self.backgroundOpacity = backgroundOpacity
        self.position = position
        self.maxLines = maxLines
    }

    private static let storageKey = "com.relay.ios.subtitleSettings"

    public func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    public static func load() -> SubtitleSettings {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let settings = try? JSONDecoder().decode(SubtitleSettings.self, from: data) else {
            return .defaultSettings
        }
        return settings
    }
}

public struct TransportSubtitleCue: Codable, Sendable {
    public let startTimeMs: UInt64
    public let endTimeMs: UInt64
    public let text: String
    public let language: String

    public init(startTimeMs: UInt64, endTimeMs: UInt64, text: String, language: String = "en") {
        self.startTimeMs = startTimeMs
        self.endTimeMs = endTimeMs
        self.text = text
        self.language = language
    }
}
