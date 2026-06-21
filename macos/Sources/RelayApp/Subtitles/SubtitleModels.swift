import Foundation

// SubtitleTrack — wraps a list of cues
struct SubtitleTrack: Sendable {
    let name: String
    let language: String?
    let cues: [SubtitleCue]
    let source: SubtitleSource

    enum SubtitleSource: String, Sendable {
        case file
        case liveTranscription
        case remote
    }

    init(name: String, language: String? = nil, cues: [SubtitleCue], source: SubtitleSource = .file) {
        self.name = name
        self.language = language
        self.cues = cues
        self.source = source
    }

    var cueCount: Int { cues.count }
    var duration: TimeInterval { cues.map(\.endTime).max() ?? 0 }

    func cue(at time: TimeInterval) -> SubtitleCue? {
        cues.first { time >= $0.startTime && time <= $0.endTime }
    }
}

// SubtitleSettings — user preferences for subtitle display
struct SubtitleSettings: Codable, Sendable {
    var fontSize: Double
    var fontWeight: String
    var textColor: String
    var backgroundColor: String
    var backgroundOpacity: Double
    var position: SubtitlePosition
    var maxLines: Int

    enum SubtitlePosition: String, Codable, CaseIterable, Sendable {
        case top
        case bottom
    }

    static let defaultSettings = SubtitleSettings(
        fontSize: 18, fontWeight: "medium",
        textColor: "#FFFFFF", backgroundColor: "#000000",
        backgroundOpacity: 0.7, position: .bottom, maxLines: 2
    )

    static let largeText = SubtitleSettings(
        fontSize: 24, fontWeight: "bold",
        textColor: "#FFFFFF", backgroundColor: "#000000",
        backgroundOpacity: 0.8, position: .bottom, maxLines: 3
    )

    private static let storageKey = "com.relay.macos.subtitleSettings"

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    static func load() -> SubtitleSettings {
        guard let data = UserDefaults.standard.data(forKey: Self.storageKey),
              let settings = try? JSONDecoder().decode(SubtitleSettings.self, from: data) else {
            return .defaultSettings
        }
        return settings
    }
}

// TransportSubtitleCue — wire format adapter for cross-platform compatibility
// Both iOS and macOS use this structure for network transport
struct TransportSubtitleCue: Codable, Sendable {
    let startTimeMs: UInt64
    let endTimeMs: UInt64
    let text: String
    let language: String

    init(from cue: SubtitleCue) {
        self.startTimeMs = cue.startTimeMs
        self.endTimeMs = cue.endTimeMs
        self.text = cue.text
        self.language = cue.language
    }

    func toSubtitleCue() -> SubtitleCue {
        SubtitleCue(startTimeMs: startTimeMs, endTimeMs: endTimeMs, text: text, language: language)
    }
}
