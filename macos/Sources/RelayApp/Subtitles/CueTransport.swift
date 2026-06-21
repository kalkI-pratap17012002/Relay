import Foundation
import Combine

@MainActor
final class CueTransport: ObservableObject {
    @Published private(set) var activeCues: [SubtitleCue] = []
    @Published private(set) var isSending = false
    @Published private(set) var isReceiving = false
    @Published private(set) var cuesSent: UInt64 = 0
    @Published private(set) var cuesReceived: UInt64 = 0

    private let webRTCClient: WebRTCClient
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private var cueDisplayTimer: Timer?
    private var pendingCues: [SubtitleCue] = []
    private var playbackStartTime: Date?

    var onCueReceived: ((SubtitleCue) -> Void)?

    init(webRTCClient: WebRTCClient) {
        self.webRTCClient = webRTCClient
    }

    // MARK: - Sending

    func sendCue(_ cue: SubtitleCue) {
        guard let data = try? encoder.encode(cue) else { return }
        webRTCClient.sendDataChannelMessage(data)
        cuesSent += 1
        isSending = true
    }

    func sendCues(from transcription: TranscriptionResult) {
        let cue = SubtitleCue(
            startTimeMs: UInt64(transcription.timestamp * 1000),
            endTimeMs: UInt64(transcription.timestamp * 1000) + 3000,
            text: transcription.text
        )
        sendCue(cue)
    }

    func startFilePlayback(cues: [SubtitleCue]) {
        stopPlayback()
        pendingCues = cues.sorted { $0.startTimeMs < $1.startTimeMs }
        playbackStartTime = Date()
        isSending = true
        scheduleCuePlayback()
    }

    func stopPlayback() {
        cueDisplayTimer?.invalidate()
        cueDisplayTimer = nil
        pendingCues = []
        playbackStartTime = nil
        isSending = false
    }

    // MARK: - Receiving

    func handleReceivedData(_ data: Data) {
        guard let cue = try? decoder.decode(SubtitleCue.self, from: data) else { return }
        cuesReceived += 1
        isReceiving = true

        activeCues.append(cue)
        onCueReceived?(cue)

        let displayDuration = max(Double(cue.endTimeMs - cue.startTimeMs) / 1000.0, 1.0)
        let cueId = cue.id
        Timer.scheduledTimer(withTimeInterval: displayDuration, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.activeCues.removeAll { $0.id == cueId }
            }
        }
    }

    func clearActiveCues() {
        activeCues = []
    }

    // MARK: - Private

    private func scheduleCuePlayback() {
        guard !pendingCues.isEmpty, let startTime = playbackStartTime else { return }

        let elapsedMs = UInt64(Date().timeIntervalSince(startTime) * 1000)

        // Send all cues whose start time has passed
        while let first = pendingCues.first, first.startTimeMs <= elapsedMs {
            let cue = pendingCues.removeFirst()
            sendCue(cue)
        }

        // Schedule next check
        if let next = pendingCues.first {
            let delayMs = next.startTimeMs - elapsedMs
            let delay = max(Double(delayMs) / 1000.0, 0.05)

            cueDisplayTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                Task { @MainActor in
                    self?.scheduleCuePlayback()
                }
            }
        } else {
            isSending = false
        }
    }
}
