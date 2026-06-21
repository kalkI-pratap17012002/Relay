import Foundation
import CoreMedia
import Combine

enum CastReceiverState: String, Sendable {
    case idle
    case incomingRequest
    case connecting
    case receiving
    case stopped
    case failed
}

struct CastSessionInfo: Sendable {
    let sessionId: String
    let senderDeviceId: String
    let senderDeviceName: String
}

@MainActor
final class CastReceiver: ObservableObject {
    @Published private(set) var state: CastReceiverState = .idle
    @Published private(set) var sessionInfo: CastSessionInfo?
    @Published private(set) var framesReceived: UInt64 = 0
    @Published private(set) var receiveDuration: TimeInterval = 0
    @Published private(set) var lastFrame: VideoFrameData?

    private let webRTCClient: WebRTCClient
    private let signalingClient: SignalingClient
    private var receiveStartTime: Date?
    private var durationTimer: Timer?

    var onFrameReceived: ((VideoFrameData) -> Void)?
    var onSubtitleCueReceived: ((Data) -> Void)?

    init(webRTCClient: WebRTCClient, signalingClient: SignalingClient) {
        self.webRTCClient = webRTCClient
        self.signalingClient = signalingClient

        webRTCClient.onVideoFrameReceived = { [weak self] frame in
            Task { @MainActor in
                self?.handleVideoFrame(frame)
            }
        }

        webRTCClient.onDataChannelMessage = { [weak self] data in
            Task { @MainActor in
                self?.onSubtitleCueReceived?(data)
            }
        }
    }

    func handleIncomingCastRequest(sessionId: String, fromDeviceId: String, deviceName: String) {
        sessionInfo = CastSessionInfo(
            sessionId: sessionId,
            senderDeviceId: fromDeviceId,
            senderDeviceName: deviceName
        )
        state = .incomingRequest
    }

    func acceptCast(using peerConnection: PeerConnection) async throws {
        guard state == .incomingRequest, let info = sessionInfo else { return }

        state = .connecting
        signalingClient.sendCastAccept(sessionId: info.sessionId, to: info.senderDeviceId)
    }

    func handleRemoteOffer(sdp: String, from deviceId: String, using peerConnection: PeerConnection) async throws {
        try await webRTCClient.acceptConnection(from: deviceId, remoteSDP: sdp, using: peerConnection)
        state = .receiving
        receiveStartTime = Date()
        startDurationTimer()
    }

    func rejectCast() {
        guard let info = sessionInfo else { return }
        signalingClient.sendCastReject(sessionId: info.sessionId, to: info.senderDeviceId)
        state = .idle
        sessionInfo = nil
    }

    func stopReceiving() {
        webRTCClient.disconnect()
        cleanup()
        state = .stopped
    }

    func handleCastEnded() {
        cleanup()
        state = .stopped
    }

    // MARK: - Private

    private func handleVideoFrame(_ frame: VideoFrameData) {
        guard state == .receiving else { return }
        framesReceived += 1
        lastFrame = frame
        onFrameReceived?(frame)
    }

    private func startDurationTimer() {
        durationTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self = self, let start = self.receiveStartTime else { return }
                self.receiveDuration = Date().timeIntervalSince(start)
            }
        }
    }

    private func cleanup() {
        durationTimer?.invalidate()
        durationTimer = nil
        receiveStartTime = nil
    }
}
