import Foundation
import CoreMedia
import RelayShared

public enum CastSenderState: String, Sendable {
    case idle
    case connecting
    case casting
    case paused
    case reconnecting
    case stopped
    case failed
}

public struct CastSession: Sendable {
    public let sessionId: String
    public let targetDeviceId: String
    public let targetDeviceName: String
    public let startedAt: Date
    public var duration: TimeInterval { Date().timeIntervalSince(startedAt) }

    public init(sessionId: String, targetDeviceId: String, targetDeviceName: String, startedAt: Date = Date()) {
        self.sessionId = sessionId
        self.targetDeviceId = targetDeviceId
        self.targetDeviceName = targetDeviceName
        self.startedAt = startedAt
    }

    public var durationFormatted: String {
        let d = Int(duration)
        let hours = d / 3600
        let minutes = (d % 3600) / 60
        let seconds = d % 60
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, seconds) }
        return String(format: "%d:%02d", minutes, seconds)
    }
}

public protocol CastSenderDelegate: AnyObject, Sendable {
    func castSender(_ sender: CastSender, didChangeState state: CastSenderState)
    func castSender(_ sender: CastSender, didUpdateStats stats: WebRTCStats)
    func castSender(_ sender: CastSender, didFailWithError error: Error)
}

public final class CastSender: @unchecked Sendable {
    public private(set) var state: CastSenderState = .idle
    public private(set) var session: CastSession?
    public private(set) var framesEncodedCount: UInt64 = 0
    public private(set) var framesSentCount: UInt64 = 0

    public weak var delegate: CastSenderDelegate?
    public var onStateChanged: ((CastSenderState) -> Void)?
    public var onStatsUpdated: ((WebRTCStats) -> Void)?

    private let webRTCClient: WebRTCClient
    private let signalingClient: SignalingClient
    private let encodePipeline: iOSEncodePipeline
    private let capture: iOSScreenCapture
    private let queue = DispatchQueue(label: "com.relay.ios.castsender")
    private var lifecycleObservers: [NSObjectProtocol] = []

    public init(
        capture: iOSScreenCapture,
        encodePipeline: iOSEncodePipeline,
        signalingClient: SignalingClient,
        webRTCConfig: WebRTCConfiguration = .defaultConfig
    ) {
        self.capture = capture
        self.encodePipeline = encodePipeline
        self.signalingClient = signalingClient
        self.webRTCClient = WebRTCClient(configuration: webRTCConfig)
        setupEncoderCallback()
        setupWebRTCCallback()
        setupLifecycleObservers()
    }

    public func startCasting(to device: DiscoveredDevice) throws {
        guard state == .idle || state == .stopped || state == .failed else { return }
        updateState(.connecting)

        let castSession = CastSession(
            sessionId: UUID().uuidString,
            targetDeviceId: device.id,
            targetDeviceName: device.name
        )
        session = castSession

        signalingClient.sendCastRequest(to: device.id, sessionId: castSession.sessionId)
    }

    public func onCastAccepted(by deviceId: String) throws {
        guard state == .connecting, let session else { return }

        let offer = webRTCClient.createOffer(for: deviceId)
        signalingClient.sendOffer(to: deviceId, sdp: offer.sdp)

        try encodePipeline.start()
        capture.startCapture(config: .lowPower)

        updateState(.casting)
    }

    public func onCastRejected() {
        updateState(.failed)
        session = nil
    }

    public func stopCasting() {
        if let session {
            signalingClient.sendCastEnd(to: session.targetDeviceId, sessionId: session.sessionId)
        }
        capture.stopCapture()
        encodePipeline.stop()
        webRTCClient.close()
        updateState(.stopped)
        session = nil
    }

    public func pauseCasting() {
        guard state == .casting else { return }
        capture.pauseCapture()
        updateState(.paused)
    }

    public func resumeCasting() {
        guard state == .paused else { return }
        capture.resumeCapture()
        updateState(.casting)
    }

    public func handleAnswer(_ sdp: String) {
        let answer = SessionDescription(type: .answer, sdp: sdp)
        webRTCClient.setRemoteDescription(answer)
    }

    public func handleICECandidate(_ candidateStr: String) {
        if let candidate = ICECandidate.deserialize(candidateStr) {
            webRTCClient.addICECandidate(candidate)
        }
    }

    public func sendSubtitleCue(_ cueData: Data) -> Bool {
        webRTCClient.sendData(cueData, on: "subtitles")
    }

    public var isCasting: Bool { state == .casting }
    public var currentStats: WebRTCStats { webRTCClient.stats }
    public var isHardwareAccelerated: Bool { encodePipeline.isHardwareAccelerated }
    public var encoderName: String { encodePipeline.encoderName }
    public var currentBitRate: Int32 { encodePipeline.currentBitRate }

    deinit {
        for observer in lifecycleObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    // MARK: - Private

    private func setupEncoderCallback() {
        encodePipeline.onEncodedFrame = { [weak self] data, isKeyFrame, timestamp in
            guard let self, self.state == .casting else { return }
            self.framesEncodedCount += 1
            self.webRTCClient.feedEncodedFrame(data, isKeyFrame: isKeyFrame, timestamp: timestamp)
            self.framesSentCount += 1
        }
    }

    private func setupWebRTCCallback() {
        webRTCClient.onConnectionStateChanged = { [weak self] state in
            guard let self else { return }
            switch state {
            case .connected:
                break
            case .disconnected:
                self.updateState(.reconnecting)
                self.webRTCClient.restart()
            case .failed:
                self.updateState(.failed)
                self.delegate?.castSender(self, didFailWithError: CastError.connectionLost)
            default:
                break
            }
        }

        webRTCClient.delegate = nil
    }

    private func setupLifecycleObservers() {
        #if os(iOS)
        let bgObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            if self?.state == .casting { self?.pauseCasting() }
        }
        let fgObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            if self?.state == .paused { self?.resumeCasting() }
        }
        lifecycleObservers = [bgObserver, fgObserver]
        #endif
    }

    private func updateState(_ newState: CastSenderState) {
        state = newState
        onStateChanged?(newState)
        delegate?.castSender(self, didChangeState: newState)
    }
}

public enum CastError: Error, LocalizedError {
    case connectionLost
    case peerRejected
    case encoderFailed(String)
    case captureFailed(String)
    case signalingFailed(String)
    case alreadyCasting

    public var errorDescription: String? {
        switch self {
        case .connectionLost: return "Cast connection lost"
        case .peerRejected: return "Peer rejected the cast request"
        case .encoderFailed(let msg): return "Encoder failed: \(msg)"
        case .captureFailed(let msg): return "Capture failed: \(msg)"
        case .signalingFailed(let msg): return "Signaling failed: \(msg)"
        case .alreadyCasting: return "Already casting to another device"
        }
    }
}
