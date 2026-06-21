import Foundation
import Combine

enum SignalingState: String, Sendable {
    case disconnected
    case connecting
    case connected
    case reconnecting
    case failed
}

struct SignalingMessage: Codable, Sendable {
    let fromDeviceId: String
    let toDeviceId: String
    let payload: SignalingPayload
}

enum SignalingPayload: Codable, Sendable {
    case sdpOffer(sdp: String)
    case sdpAnswer(sdp: String)
    case iceCandidate(candidate: String, sdpMid: String?, sdpMLineIndex: Int32)
    case castRequest(sessionId: String)
    case castAccept(sessionId: String)
    case castReject(sessionId: String)
    case castEnd(sessionId: String)
    case hangup

    private enum CodingKeys: String, CodingKey {
        case type, sdp, candidate, sdpMid, sdpMLineIndex, sessionId
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .sdpOffer(let sdp):
            try container.encode("sdp_offer", forKey: .type)
            try container.encode(sdp, forKey: .sdp)
        case .sdpAnswer(let sdp):
            try container.encode("sdp_answer", forKey: .type)
            try container.encode(sdp, forKey: .sdp)
        case .iceCandidate(let candidate, let sdpMid, let sdpMLineIndex):
            try container.encode("ice_candidate", forKey: .type)
            try container.encode(candidate, forKey: .candidate)
            try container.encodeIfPresent(sdpMid, forKey: .sdpMid)
            try container.encode(sdpMLineIndex, forKey: .sdpMLineIndex)
        case .castRequest(let sessionId):
            try container.encode("cast_request", forKey: .type)
            try container.encode(sessionId, forKey: .sessionId)
        case .castAccept(let sessionId):
            try container.encode("cast_accept", forKey: .type)
            try container.encode(sessionId, forKey: .sessionId)
        case .castReject(let sessionId):
            try container.encode("cast_reject", forKey: .type)
            try container.encode(sessionId, forKey: .sessionId)
        case .castEnd(let sessionId):
            try container.encode("cast_end", forKey: .type)
            try container.encode(sessionId, forKey: .sessionId)
        case .hangup:
            try container.encode("hangup", forKey: .type)
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "sdp_offer":
            self = .sdpOffer(sdp: try container.decode(String.self, forKey: .sdp))
        case "sdp_answer":
            self = .sdpAnswer(sdp: try container.decode(String.self, forKey: .sdp))
        case "ice_candidate":
            self = .iceCandidate(
                candidate: try container.decode(String.self, forKey: .candidate),
                sdpMid: try container.decodeIfPresent(String.self, forKey: .sdpMid),
                sdpMLineIndex: try container.decode(Int32.self, forKey: .sdpMLineIndex)
            )
        case "cast_request":
            self = .castRequest(sessionId: try container.decode(String.self, forKey: .sessionId))
        case "cast_accept":
            self = .castAccept(sessionId: try container.decode(String.self, forKey: .sessionId))
        case "cast_reject":
            self = .castReject(sessionId: try container.decode(String.self, forKey: .sessionId))
        case "cast_end":
            self = .castEnd(sessionId: try container.decode(String.self, forKey: .sessionId))
        case "hangup":
            self = .hangup
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: container, debugDescription: "Unknown type: \(type)")
        }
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
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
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

        guard let data = try? encoder.encode(message),
              let text = String(data: data, encoding: .utf8) else { return }

        webSocketTask?.send(.string(text)) { [weak self] error in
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

        guard let signalingMessage = try? decoder.decode(SignalingMessage.self, from: data) else { return }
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
