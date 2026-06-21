import Foundation
import RelayShared

public enum SignalingState: String, Sendable {
    case disconnected
    case connecting
    case connected
    case reconnecting
    case failed
}

public enum SignalingPayload: Sendable {
    case sdpOffer(sdp: String)
    case sdpAnswer(sdp: String)
    case iceCandidate(candidate: String, sdpMid: String?, sdpMLineIndex: Int32)
    case castRequest(sessionId: String)
    case castAccept(sessionId: String)
    case castReject(sessionId: String)
    case castEnd(sessionId: String)
    case hangup
}

public struct SignalingMessage: Sendable {
    public let fromDeviceId: String
    public let toDeviceId: String
    public let payload: SignalingPayload

    public init(fromDeviceId: String, toDeviceId: String, payload: SignalingPayload) {
        self.fromDeviceId = fromDeviceId
        self.toDeviceId = toDeviceId
        self.payload = payload
    }
}

public protocol SignalingClientDelegate: AnyObject, Sendable {
    func signalingClient(_ client: SignalingClient, didChangeState state: SignalingState)
    func signalingClient(_ client: SignalingClient, didReceiveMessage message: SignalingMessage)
    func signalingClient(_ client: SignalingClient, didFailWithError error: Error)
}

public final class SignalingClient: @unchecked Sendable {
    public private(set) var state: SignalingState = .disconnected
    public private(set) var serverURL: URL?
    public private(set) var deviceId: String
    public private(set) var reconnectAttempts: Int = 0
    public let maxReconnectAttempts: Int = 5

    public weak var delegate: SignalingClientDelegate?
    public var onStateChanged: ((SignalingState) -> Void)?
    public var onMessageReceived: ((SignalingMessage) -> Void)?

    private var webSocketTask: URLSessionWebSocketTask?
    private var urlSession: URLSession
    private var reconnectTimer: DispatchWorkItem?
    private var pingTimer: DispatchSourceTimer?
    private var messageQueue: [SignalingMessage] = []
    private let queue = DispatchQueue(label: "com.relay.ios.signaling")

    public init(deviceId: String, urlSession: URLSession = .shared) {
        self.deviceId = deviceId
        self.urlSession = urlSession
    }

    public func connect(to url: URL) {
        queue.async { [weak self] in
            guard let self else { return }
            self.serverURL = url
            self.reconnectAttempts = 0
            self.performConnect(url)
        }
    }

    public func disconnect() {
        queue.async { [weak self] in
            guard let self else { return }
            self.reconnectTimer?.cancel()
            self.reconnectTimer = nil
            self.stopPingTimer()
            self.webSocketTask?.cancel(with: .goingAway, reason: nil)
            self.webSocketTask = nil
            self.updateState(.disconnected)
        }
    }

    public func send(_ message: SignalingMessage) {
        queue.async { [weak self] in
            guard let self else { return }
            guard self.state == .connected, let ws = self.webSocketTask else {
                self.messageQueue.append(message)
                return
            }
            self.doSend(message, on: ws)
        }
    }

    public func sendOffer(to peerId: String, sdp: String) {
        send(SignalingMessage(fromDeviceId: deviceId, toDeviceId: peerId, payload: .sdpOffer(sdp: sdp)))
    }

    public func sendAnswer(to peerId: String, sdp: String) {
        send(SignalingMessage(fromDeviceId: deviceId, toDeviceId: peerId, payload: .sdpAnswer(sdp: sdp)))
    }

    public func sendICECandidate(to peerId: String, candidate: String, sdpMid: String?, sdpMLineIndex: Int32) {
        send(SignalingMessage(fromDeviceId: deviceId, toDeviceId: peerId, payload: .iceCandidate(candidate: candidate, sdpMid: sdpMid, sdpMLineIndex: sdpMLineIndex)))
    }

    public func sendCastRequest(to peerId: String, sessionId: String) {
        send(SignalingMessage(fromDeviceId: deviceId, toDeviceId: peerId, payload: .castRequest(sessionId: sessionId)))
    }

    public func sendCastAccept(to peerId: String, sessionId: String) {
        send(SignalingMessage(fromDeviceId: deviceId, toDeviceId: peerId, payload: .castAccept(sessionId: sessionId)))
    }

    public func sendCastReject(to peerId: String, sessionId: String) {
        send(SignalingMessage(fromDeviceId: deviceId, toDeviceId: peerId, payload: .castReject(sessionId: sessionId)))
    }

    public func sendCastEnd(to peerId: String, sessionId: String) {
        send(SignalingMessage(fromDeviceId: deviceId, toDeviceId: peerId, payload: .castEnd(sessionId: sessionId)))
    }

    public func sendHangup(to peerId: String) {
        send(SignalingMessage(fromDeviceId: deviceId, toDeviceId: peerId, payload: .hangup))
    }

    public var isConnected: Bool { state == .connected }

    // MARK: - Private

    private func performConnect(_ url: URL) {
        updateState(.connecting)
        let ws = urlSession.webSocketTask(with: url)
        webSocketTask = ws
        ws.resume()

        updateState(.connected)
        startReceiving(on: ws)
        startPingTimer(on: ws)
        flushMessageQueue()
    }

    private func doSend(_ message: SignalingMessage, on ws: URLSessionWebSocketTask) {
        var payloadDict: [String: Any] = [:]
        switch message.payload {
        case .sdpOffer(let sdp):
            payloadDict["type"] = "sdp_offer"
            payloadDict["sdp"] = sdp
        case .sdpAnswer(let sdp):
            payloadDict["type"] = "sdp_answer"
            payloadDict["sdp"] = sdp
        case .iceCandidate(let candidate, let sdpMid, let sdpMLineIndex):
            payloadDict["type"] = "ice_candidate"
            payloadDict["candidate"] = candidate
            if let mid = sdpMid { payloadDict["sdpMid"] = mid }
            payloadDict["sdpMLineIndex"] = sdpMLineIndex
        case .castRequest(let sessionId):
            payloadDict["type"] = "cast_request"
            payloadDict["sessionId"] = sessionId
        case .castAccept(let sessionId):
            payloadDict["type"] = "cast_accept"
            payloadDict["sessionId"] = sessionId
        case .castReject(let sessionId):
            payloadDict["type"] = "cast_reject"
            payloadDict["sessionId"] = sessionId
        case .castEnd(let sessionId):
            payloadDict["type"] = "cast_end"
            payloadDict["sessionId"] = sessionId
        case .hangup:
            payloadDict["type"] = "hangup"
        }

        let json: [String: Any] = [
            "fromDeviceId": message.fromDeviceId,
            "toDeviceId": message.toDeviceId,
            "payload": payloadDict,
        ]

        guard let data = try? JSONSerialization.data(withJSONObject: json) else { return }
        ws.send(.data(data)) { [weak self] error in
            if let error {
                self?.handleError(error)
            }
        }
    }

    private func startReceiving(on ws: URLSessionWebSocketTask) {
        ws.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let message):
                self.handleWebSocketMessage(message)
                self.startReceiving(on: ws)
            case .failure(let error):
                self.handleDisconnect(error: error)
            }
        }
    }

    private func handleWebSocketMessage(_ wsMessage: URLSessionWebSocketTask.Message) {
        let data: Data
        switch wsMessage {
        case .data(let d): data = d
        case .string(let s): data = Data(s.utf8)
        @unknown default: return
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let fromDeviceId = json["fromDeviceId"] as? String,
              let toDeviceId = json["toDeviceId"] as? String,
              let payloadDict = json["payload"] as? [String: Any],
              let typeStr = payloadDict["type"] as? String else { return }

        let payload: SignalingPayload
        switch typeStr {
        case "sdp_offer":
            guard let sdp = payloadDict["sdp"] as? String else { return }
            payload = .sdpOffer(sdp: sdp)
        case "sdp_answer":
            guard let sdp = payloadDict["sdp"] as? String else { return }
            payload = .sdpAnswer(sdp: sdp)
        case "ice_candidate":
            guard let candidate = payloadDict["candidate"] as? String else { return }
            let sdpMid = payloadDict["sdpMid"] as? String
            let sdpMLineIndex = (payloadDict["sdpMLineIndex"] as? NSNumber)?.int32Value ?? 0
            payload = .iceCandidate(candidate: candidate, sdpMid: sdpMid, sdpMLineIndex: sdpMLineIndex)
        case "cast_request":
            guard let sessionId = payloadDict["sessionId"] as? String else { return }
            payload = .castRequest(sessionId: sessionId)
        case "cast_accept":
            guard let sessionId = payloadDict["sessionId"] as? String else { return }
            payload = .castAccept(sessionId: sessionId)
        case "cast_reject":
            guard let sessionId = payloadDict["sessionId"] as? String else { return }
            payload = .castReject(sessionId: sessionId)
        case "cast_end":
            guard let sessionId = payloadDict["sessionId"] as? String else { return }
            payload = .castEnd(sessionId: sessionId)
        case "hangup":
            payload = .hangup
        default:
            return
        }

        let message = SignalingMessage(fromDeviceId: fromDeviceId, toDeviceId: toDeviceId, payload: payload)
        delegate?.signalingClient(self, didReceiveMessage: message)
        onMessageReceived?(message)
    }

    private func handleDisconnect(error: Error) {
        queue.async { [weak self] in
            guard let self else { return }
            self.webSocketTask = nil
            self.stopPingTimer()

            if self.reconnectAttempts < self.maxReconnectAttempts, let url = self.serverURL {
                self.updateState(.reconnecting)
                self.reconnectAttempts += 1
                let delay = min(pow(2.0, Double(self.reconnectAttempts)), 30.0)
                let workItem = DispatchWorkItem { [weak self] in
                    self?.performConnect(url)
                }
                self.reconnectTimer = workItem
                self.queue.asyncAfter(deadline: .now() + delay, execute: workItem)
            } else {
                self.updateState(.failed)
                self.delegate?.signalingClient(self, didFailWithError: error)
            }
        }
    }

    private func handleError(_ error: Error) {
        delegate?.signalingClient(self, didFailWithError: error)
    }

    private func flushMessageQueue() {
        guard let ws = webSocketTask else { return }
        let pending = messageQueue
        messageQueue.removeAll()
        for message in pending {
            doSend(message, on: ws)
        }
    }

    private func startPingTimer(on ws: URLSessionWebSocketTask) {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 30, repeating: 30)
        timer.setEventHandler { [weak ws] in
            ws?.sendPing { _ in }
        }
        timer.resume()
        pingTimer = timer
    }

    private func stopPingTimer() {
        pingTimer?.cancel()
        pingTimer = nil
    }

    private func updateState(_ newState: SignalingState) {
        state = newState
        delegate?.signalingClient(self, didChangeState: newState)
        onStateChanged?(newState)
    }
}

public enum SignalingError: Error, LocalizedError {
    case connectionFailed(String)
    case messageEncodingFailed
    case notConnected
    case serverUnreachable

    public var errorDescription: String? {
        switch self {
        case .connectionFailed(let msg): return "Signaling connection failed: \(msg)"
        case .messageEncodingFailed: return "Failed to encode signaling message"
        case .notConnected: return "Not connected to signaling server"
        case .serverUnreachable: return "Signaling server unreachable"
        }
    }
}
