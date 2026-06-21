import Foundation
import CoreMedia

public enum CastReceiverState: String, Sendable {
    case idle
    case waitingForOffer
    case connecting
    case receiving
    case paused
    case stopped
    case failed
}

public struct IncomingCast: Sendable {
    public let senderDeviceId: String
    public let senderDeviceName: String
    public let senderPlatform: String
    public let sessionId: String
    public let startedAt: Date

    public init(senderDeviceId: String, senderDeviceName: String, senderPlatform: String, sessionId: String = UUID().uuidString, startedAt: Date = Date()) {
        self.senderDeviceId = senderDeviceId
        self.senderDeviceName = senderDeviceName
        self.senderPlatform = senderPlatform
        self.sessionId = sessionId
        self.startedAt = startedAt
    }

    public var duration: TimeInterval { Date().timeIntervalSince(startedAt) }

    public var durationFormatted: String {
        let d = Int(duration)
        let hours = d / 3600
        let minutes = (d % 3600) / 60
        let seconds = d % 60
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, seconds) }
        return String(format: "%d:%02d", minutes, seconds)
    }
}

public protocol CastReceiverDelegate: AnyObject, Sendable {
    func castReceiver(_ receiver: CastReceiver, didChangeState state: CastReceiverState)
    func castReceiver(_ receiver: CastReceiver, didReceiveIncomingCast cast: IncomingCast)
    func castReceiver(_ receiver: CastReceiver, didReceiveVideoFrame frame: CMSampleBuffer)
    func castReceiver(_ receiver: CastReceiver, didReceiveSubtitleCue cue: Data)
    func castReceiver(_ receiver: CastReceiver, didUpdateStats stats: WebRTCStats)
}

public final class CastReceiver: @unchecked Sendable {
    public private(set) var state: CastReceiverState = .idle
    public private(set) var incomingCast: IncomingCast?
    public private(set) var framesReceivedCount: UInt64 = 0
    public private(set) var subtitleCuesReceived: UInt64 = 0

    public weak var delegate: CastReceiverDelegate?
    public var onStateChanged: ((CastReceiverState) -> Void)?
    public var onSubtitleCue: ((Data) -> Void)?
    public var onVideoFrame: ((CMSampleBuffer) -> Void)?
    public var onIncomingCastRequest: ((IncomingCast) -> Void)?

    private let webRTCClient: WebRTCClient
    private let signalingClient: SignalingClient
    private let queue = DispatchQueue(label: "com.relay.ios.castreceiver")
    private var autoAccept: Bool = false

    public init(
        signalingClient: SignalingClient,
        webRTCConfig: WebRTCConfiguration = .defaultConfig,
        autoAccept: Bool = false
    ) {
        self.signalingClient = signalingClient
        self.webRTCClient = WebRTCClient(configuration: webRTCConfig)
        self.autoAccept = autoAccept
        setupCallbacks()
    }

    public func startListening() {
        updateState(.waitingForOffer)
    }

    public func stopListening() {
        updateState(.idle)
    }

    public func handleIncomingOffer(from senderId: String, senderName: String, senderPlatform: String, sdp: String) {
        let cast = IncomingCast(
            senderDeviceId: senderId,
            senderDeviceName: senderName,
            senderPlatform: senderPlatform
        )
        incomingCast = cast
        delegate?.castReceiver(self, didReceiveIncomingCast: cast)
        onIncomingCastRequest?(cast)

        if autoAccept {
            acceptCast(sdp: sdp)
        }
    }

    public func acceptCast(sdp: String) {
        guard let cast = incomingCast else { return }
        updateState(.connecting)

        let remoteOffer = SessionDescription(type: .offer, sdp: sdp)
        let answer = webRTCClient.createAnswer(for: cast.senderDeviceId, remoteOffer: remoteOffer)
        signalingClient.sendAnswer(to: cast.senderDeviceId, sdp: answer.sdp)

        updateState(.receiving)
    }

    public func rejectCast() {
        guard let cast = incomingCast else { return }
        signalingClient.sendHangup(to: cast.senderDeviceId)
        incomingCast = nil
        updateState(.waitingForOffer)
    }

    public func stopReceiving() {
        webRTCClient.close()
        incomingCast = nil
        framesReceivedCount = 0
        subtitleCuesReceived = 0
        updateState(.stopped)
    }

    public func handleICECandidate(_ candidateStr: String) {
        if let candidate = ICECandidate.deserialize(candidateStr) {
            webRTCClient.addICECandidate(candidate)
        }
    }

    public func handleHangup() {
        webRTCClient.close()
        incomingCast = nil
        updateState(.stopped)
    }

    public var isReceiving: Bool { state == .receiving }
    public var currentStats: WebRTCStats { webRTCClient.stats }

    // MARK: - Private

    private func setupCallbacks() {
        webRTCClient.onConnectionStateChanged = { [weak self] state in
            guard let self else { return }
            switch state {
            case .connected:
                self.updateState(.receiving)
            case .disconnected:
                self.updateState(.paused)
            case .failed:
                self.updateState(.failed)
            default:
                break
            }
        }

        webRTCClient.onDataChannelMessage = { [weak self] data, channel in
            guard let self else { return }
            if channel == "subtitles" {
                self.subtitleCuesReceived += 1
                self.delegate?.castReceiver(self, didReceiveSubtitleCue: data)
                self.onSubtitleCue?(data)
            }
        }

        webRTCClient.onVideoFrame = { [weak self] frame in
            guard let self else { return }
            self.framesReceivedCount += 1
            self.delegate?.castReceiver(self, didReceiveVideoFrame: frame)
            self.onVideoFrame?(frame)
        }
    }

    private func updateState(_ newState: CastReceiverState) {
        state = newState
        onStateChanged?(newState)
        delegate?.castReceiver(self, didChangeState: newState)
    }
}
