import Foundation
import RelayShared

public final class CueTransport: @unchecked Sendable {
    public private(set) var isSending: Bool = false
    public private(set) var isReceiving: Bool = false
    public private(set) var cuesSent: UInt64 = 0
    public private(set) var cuesReceived: UInt64 = 0

    public var onCueReceived: ((SubtitleCue) -> Void)?

    private let sendFunction: (Data, String) -> Bool
    private let channelName: String

    public init(channelName: String = RelayConstants.subtitleDataChannelLabel, sendFunction: @escaping (Data, String) -> Bool) {
        self.channelName = channelName
        self.sendFunction = sendFunction
    }

    public func startSending() {
        isSending = true
    }

    public func stopSending() {
        isSending = false
    }

    public func startReceiving() {
        isReceiving = true
    }

    public func stopReceiving() {
        isReceiving = false
        onCueReceived = nil
    }

    public func sendCue(_ cue: SubtitleCue) -> Bool {
        guard isSending else { return false }
        guard let data = cue.toTransportData() else { return false }
        let success = sendFunction(data, channelName)
        if success { cuesSent += 1 }
        return success
    }

    public func receivedData(_ data: Data) {
        guard isReceiving else { return }
        guard let cue = SubtitleCue.fromTransportData(data) else { return }
        cuesReceived += 1
        onCueReceived?(cue)
    }

    public func reset() {
        cuesSent = 0
        cuesReceived = 0
        isSending = false
        isReceiving = false
    }
}

public final class SubtitleRenderer: @unchecked Sendable {
    public private(set) var activeCues: [SubtitleCue] = []
    public private(set) var settings: SubtitleSettings
    public private(set) var isVisible: Bool = true

    public var onCuesChanged: (([SubtitleCue]) -> Void)?

    private var allCues: [SubtitleCue] = []
    private var displayTimer: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "com.relay.ios.subtitlerenderer")

    public init(settings: SubtitleSettings = .defaultSettings) {
        self.settings = settings
    }

    public func addCue(_ cue: SubtitleCue) {
        queue.async { [weak self] in
            guard let self else { return }
            self.allCues.append(cue)
            self.activeCues = [cue]
            self.onCuesChanged?(self.activeCues)

            let duration = cue.duration > 0 ? cue.duration : 3.0
            self.queue.asyncAfter(deadline: .now() + duration) { [weak self] in
                guard let self else { return }
                self.activeCues.removeAll { $0.id == cue.id }
                self.onCuesChanged?(self.activeCues)
            }
        }
    }

    public func loadTrack(_ track: SubtitleTrack) {
        queue.async { [weak self] in
            self?.allCues = track.cues
        }
    }

    public func seekTo(time: TimeInterval) {
        queue.async { [weak self] in
            guard let self else { return }
            self.activeCues = self.allCues.filter { $0.isActive(at: time) }
            self.onCuesChanged?(self.activeCues)
        }
    }

    public func startPlayback(from startTime: TimeInterval = 0) {
        var currentTime = startTime
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 0.1)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            currentTime += 0.1
            self.seekTo(time: currentTime)
        }
        timer.resume()
        displayTimer = timer
    }

    public func stopPlayback() {
        displayTimer?.cancel()
        displayTimer = nil
        activeCues.removeAll()
        onCuesChanged?([])
    }

    public func clearAll() {
        stopPlayback()
        allCues.removeAll()
        activeCues.removeAll()
        onCuesChanged?([])
    }

    public func updateSettings(_ newSettings: SubtitleSettings) {
        settings = newSettings
    }

    public func toggleVisibility() {
        isVisible = !isVisible
    }

    public var currentText: String {
        activeCues.map { $0.text }.joined(separator: "\n")
    }
}
