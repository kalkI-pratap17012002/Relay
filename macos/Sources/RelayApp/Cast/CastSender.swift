import Foundation
import CoreMedia
import Combine

enum CastSessionState: String, Sendable {
    case idle
    case requesting
    case waitingForAccept
    case connecting
    case casting
    case stopping
    case stopped
    case failed
}

@MainActor
final class CastSender: ObservableObject {
    @Published private(set) var state: CastSessionState = .idle
    @Published private(set) var sessionId: String = ""
    @Published private(set) var targetDeviceName: String = ""
    @Published private(set) var framesSent: UInt64 = 0
    @Published private(set) var castDuration: TimeInterval = 0
    @Published private(set) var currentBitRate: Int32 = 4_000_000

    private let encodePipeline: EncodePipeline
    private let webRTCClient: WebRTCClient
    private let signalingClient: SignalingClient
    private var castStartTime: Date?
    private var durationTimer: Timer?

    init(encodePipeline: EncodePipeline, webRTCClient: WebRTCClient, signalingClient: SignalingClient) {
        self.encodePipeline = encodePipeline
        self.webRTCClient = webRTCClient
        self.signalingClient = signalingClient

        encodePipeline.onEncodedFrame = { [weak self] data, isKeyFrame, timestamp in
            Task { @MainActor in
                self?.handleEncodedFrame(data: data, isKeyFrame: isKeyFrame, timestamp: timestamp)
            }
        }
    }

    func startCast(to deviceId: String, deviceName: String, config: EncoderConfiguration = .lowLatency1080p) async throws {
        guard state == .idle || state == .stopped || state == .failed else { return }

        sessionId = UUID().uuidString
        targetDeviceName = deviceName
        state = .requesting

        signalingClient.sendCastRequest(sessionId: sessionId, to: deviceId)
        state = .waitingForAccept
    }

    func onCastAccepted(by deviceId: String, using peerConnection: PeerConnection) async throws {
        state = .connecting

        try await webRTCClient.initiateConnection(to: deviceId, using: peerConnection)

        try await encodePipeline.start(config: .lowLatency1080p)

        state = .casting
        castStartTime = Date()
        startDurationTimer()
    }

    func onCastRejected() {
        state = .failed
        cleanup()
    }

    func stopCast() {
        guard state == .casting || state == .connecting else { return }

        state = .stopping
        encodePipeline.stop()
        webRTCClient.disconnect()
        cleanup()
        state = .stopped
    }

    func updateBitRate(_ bitRate: Int32) {
        currentBitRate = bitRate
        encodePipeline.updateBitRate(bitRate)
    }

    // MARK: - Private

    private func handleEncodedFrame(data: Data, isKeyFrame: Bool, timestamp: CMTime) {
        guard state == .casting else { return }

        let frame = VideoFrameData(
            data: data,
            isKeyFrame: isKeyFrame,
            timestamp: timestamp,
            width: 1920,
            height: 1080
        )
        webRTCClient.sendVideoFrame(frame)
        framesSent += 1
    }

    private func startDurationTimer() {
        durationTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self = self, let start = self.castStartTime else { return }
                self.castDuration = Date().timeIntervalSince(start)
            }
        }
    }

    private func cleanup() {
        durationTimer?.invalidate()
        durationTimer = nil
        castStartTime = nil
    }
}
