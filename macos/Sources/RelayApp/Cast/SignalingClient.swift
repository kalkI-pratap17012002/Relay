import Foundation
import Combine
import RelayShared

enum SignalingState: String, Sendable {
    case disconnected
    case connecting
    case connected
    case reconnecting
    case failed
}

struct SignalingMessage: Sendable {
    let fromDeviceId: String
    let toDeviceId: String
    let payload: SignalingPayload
}

enum SignalingPayload: Sendable {
    case sdpOffer(sdp: String)
    case sdpAnswer(sdp: String)
    case iceCandidate(candidate: String, sdpMid: String?, sdpMLineIndex: Int32)
    case castRequest(sessionId: String)
    case castAccept(sessionId: String)
    case castReject(sessionId: String)
    case castEnd(sessionId: String)
    case hangup
}

// Wire format is the shared Protobuf SignalingMessage (binary), not JSON — every platform must
// use the same encoding on the signaling WebSocket for cross-platform compatibility.
extension SignalingMessage {
    func toProto() -> Relay_SignalingMessage {
        var proto = Relay_SignalingMessage()
        proto.fromDeviceID = fromDeviceId
        proto.toDeviceID = toDeviceId
        switch payload {
        case .sdpOffer(let sdp):
            proto.sdp = Relay_SDPMessage.with { $0.type = "offer"; $0.sdp = sdp }
        case .sdpAnswer(let sdp):
            proto.sdp = Relay_SDPMessage.with { $0.type = "answer"; $0.sdp = sdp }
        case .iceCandidate(let candidate, let sdpMid, let sdpMLineIndex):
            proto.ice = Relay_ICECandidate.with {
                $0.candidate = candidate
                $0.sdpMid = sdpMid ?? ""
                $0.sdpMlineIndex = sdpMLineIndex
            }
        case .castRequest(let sessionId):
            proto.castRequest = Relay_CastRequest.with { $0.sessionID = sessionId }
        case .castAccept(let sessionId):
            proto.castAccept = Relay_CastAccept.with { $0.sessionID = sessionId }
        case .castReject(let sessionId):
            proto.castReject = Relay_CastReject.with { $0.sessionID = sessionId }
        case .castEnd(let sessionId):
            proto.castEnd = Relay_CastEnd.with { $0.sessionID = sessionId }
        case .hangup:
            proto.hangup = Relay_Hangup()
        }
        return proto
    }

    init?(proto: Relay_SignalingMessage) {
        let payload: SignalingPayload
        switch proto.payload {
        case .sdp(let sdpMessage):
            payload = sdpMessage.type == "answer" ? .sdpAnswer(sdp: sdpMessage.sdp) : .sdpOffer(sdp: sdpMessage.sdp)
        case .ice(let ice):
            payload = .iceCandidate(candidate: ice.candidate, sdpMid: ice.sdpMid.isEmpty ? nil : ice.sdpMid, sdpMLineIndex: ice.sdpMlineIndex)
        case .castRequest(let request):
            payload = .castRequest(sessionId: request.sessionID)
        case .castAccept(let accept):
            payload = .castAccept(sessionId: accept.sessionID)
        case .castReject(let reject):
            payload = .castReject(sessionId: reject.sessionID)
        case .castEnd(let end):
            payload = .castEnd(sessionId: end.sessionID)
        case .hangup:
            payload = .hangup
        case .none:
            return nil
        }
        self.fromDeviceId = proto.fromDeviceID
        self.toDeviceId = proto.toDeviceID
        self.payload = payload
    }
}

protocol SignalingClientDelegate: AnyObject, Sendable {
    func signalingClient(_ client: SignalingClient, didChangeState state: SignalingState)
    func signalingClient(_ client: SignalingClient, didReceiveMessage message: SignalingMessage)
}

@MainActor
final class SignalingClient: ObservableObject {
    @Published private(set) var state: SignalingState = .disconnected

    private var webSocketTask: URLSessionWebSocketTask?
    private let localDeviceId: String
    private var reconnectAttempts = 0
    private let maxReconnectAttempts = 5
    private var reconnectTimer: Timer?
    private var serverURL: URL?
    private var pingTimer: Timer?

    weak var delegate: SignalingClientDelegate?

    init(localDeviceId: String) {
        self.localDeviceId = localDeviceId
    }

    func connect(to url: URL) {
        guard state != .connecting && state != .connected else { return }

        serverURL = url
        state = .connecting
        reconnectAttempts = 0
        let session = URLSession(configuration: .default)
        webSocketTask = session.webSocketTask(with: url)
        webSocketTask?.resume()

        state = .connected
        receiveMessage()
        startPingTimer()
    }

    func disconnect() {
        reconnectTimer?.invalidate()
        reconnectTimer = nil
        pingTimer?.invalidate()
        pingTimer = nil
        webSocketTask?.cancel(with: .goingAway, reason: nil)
        webSocketTask = nil
        state = .disconnected
    }

    func send(_ payload: SignalingPayload, to targetDeviceId: String) {
        let message = SignalingMessage(
            fromDeviceId: localDeviceId,
            toDeviceId: targetDeviceId,
            payload: payload
        )

        guard let data = try? message.toProto().serializedData() else { return }

        webSocketTask?.send(.data(data)) { [weak self] error in
            if let error = error {
                Task { @MainActor in
                    self?.handleConnectionError(error)
                }
            }
        }
    }

    func sendOffer(sdp: String, to targetDeviceId: String) {
        send(.sdpOffer(sdp: sdp), to: targetDeviceId)
    }

    func sendAnswer(sdp: String, to targetDeviceId: String) {
        send(.sdpAnswer(sdp: sdp), to: targetDeviceId)
    }

    func sendICECandidate(_ candidate: String, sdpMid: String?, sdpMLineIndex: Int32, to targetDeviceId: String) {
        send(.iceCandidate(candidate: candidate, sdpMid: sdpMid, sdpMLineIndex: sdpMLineIndex), to: targetDeviceId)
    }

    func sendCastRequest(sessionId: String, to targetDeviceId: String) {
        send(.castRequest(sessionId: sessionId), to: targetDeviceId)
    }

    func sendCastAccept(sessionId: String, to targetDeviceId: String) {
        send(.castAccept(sessionId: sessionId), to: targetDeviceId)
    }

    func sendCastReject(sessionId: String, to targetDeviceId: String) {
        send(.castReject(sessionId: sessionId), to: targetDeviceId)
    }

    func sendCastEnd(sessionId: String, to targetDeviceId: String) {
        send(.castEnd(sessionId: sessionId), to: targetDeviceId)
    }

    func sendHangup(to targetDeviceId: String) {
        send(.hangup, to: targetDeviceId)
    }

    // MARK: - Private

    private func receiveMessage() {
        webSocketTask?.receive { [weak self] result in
            Task { @MainActor in
                guard let self = self else { return }
                switch result {
                case .success(let message):
                    self.handleWebSocketMessage(message)
                    self.receiveMessage()
                case .failure(let error):
                    self.handleConnectionError(error)
                }
            }
        }
    }

    private func handleWebSocketMessage(_ message: URLSessionWebSocketTask.Message) {
        let data: Data
        switch message {
        case .string(let text):
            guard let textData = text.data(using: .utf8) else { return }
            data = textData
        case .data(let rawData):
            data = rawData
        @unknown default:
            return
        }

        guard let proto = try? Relay_SignalingMessage(serializedBytes: data),
              let signalingMessage = SignalingMessage(proto: proto) else { return }
        delegate?.signalingClient(self, didReceiveMessage: signalingMessage)
    }

    private func handleConnectionError(_ error: Error) {
        state = .disconnected
        attemptReconnect()
    }

    private func attemptReconnect() {
        guard reconnectAttempts < maxReconnectAttempts, let url = serverURL else {
            state = .failed
            return
        }

        reconnectAttempts += 1
        state = .reconnecting
        let delay = min(pow(2.0, Double(reconnectAttempts)), 30.0)

        reconnectTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                self.webSocketTask = nil
                self.connect(to: url)
            }
        }
    }

    private func startPingTimer() {
        pingTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.webSocketTask?.sendPing { _ in }
        }
    }
}
