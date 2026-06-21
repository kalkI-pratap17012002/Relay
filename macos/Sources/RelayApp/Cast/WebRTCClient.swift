import Foundation
import CoreMedia
import Combine

enum PeerConnectionState: String, Sendable {
    case new
    case connecting
    case connected
    case disconnected
    case failed
    case closed
}

struct VideoFrameData: Sendable {
    let data: Data
    let isKeyFrame: Bool
    let timestamp: CMTime
    let width: Int32
    let height: Int32
}

protocol PeerConnectionDelegate: AnyObject, Sendable {
    func peerConnection(_ pc: PeerConnection, didChangeState state: PeerConnectionState)
    func peerConnection(_ pc: PeerConnection, didReceiveVideoFrame frame: VideoFrameData)
    func peerConnection(_ pc: PeerConnection, didReceiveDataChannelMessage data: Data)
    func peerConnection(_ pc: PeerConnection, didGenerateICECandidate candidate: String, sdpMid: String?, sdpMLineIndex: Int32)
}

protocol PeerConnection: AnyObject, Sendable {
    var connectionState: PeerConnectionState { get }
    var delegate: PeerConnectionDelegate? { get set }

    func createOffer() async throws -> String
    func createAnswer(remoteSDP: String) async throws -> String
    func setRemoteAnswer(_ sdp: String) async throws
    func addICECandidate(_ candidate: String, sdpMid: String?, sdpMLineIndex: Int32) async throws
    func sendVideoFrame(_ frame: VideoFrameData)
    func sendDataChannelMessage(_ data: Data)
    func close()
}

@MainActor
final class WebRTCClient: ObservableObject {
    @Published private(set) var connectionState: PeerConnectionState = .new
    @Published private(set) var isConnected = false
    @Published private(set) var dataChannelOpen = false
    @Published private(set) var receivedFrameCount: UInt64 = 0
    @Published private(set) var sentFrameCount: UInt64 = 0

    private let signalingClient: SignalingClient
    private let localDeviceId: String
    private var peerConnection: PeerConnection?
    private var remoteDeviceId: String?
    private let peerConnectionDelegate: WebRTCPeerDelegate

    var onVideoFrameReceived: ((VideoFrameData) -> Void)?
    var onDataChannelMessage: ((Data) -> Void)?

    init(signalingClient: SignalingClient, localDeviceId: String) {
        self.signalingClient = signalingClient
        self.localDeviceId = localDeviceId
        self.peerConnectionDelegate = WebRTCPeerDelegate()

        peerConnectionDelegate.onStateChange = { [weak self] state in
            Task { @MainActor in
                self?.connectionState = state
                self?.isConnected = state == .connected
            }
        }
        peerConnectionDelegate.onVideoFrame = { [weak self] frame in
            Task { @MainActor in
                self?.receivedFrameCount += 1
                self?.onVideoFrameReceived?(frame)
            }
        }
        peerConnectionDelegate.onDataMessage = { [weak self] data in
            Task { @MainActor in
                self?.onDataChannelMessage?(data)
            }
        }
        peerConnectionDelegate.onICECandidate = { [weak self] candidate, sdpMid, sdpMLineIndex in
            Task { @MainActor in
                guard let self = self, let remoteId = self.remoteDeviceId else { return }
                self.signalingClient.sendICECandidate(candidate, sdpMid: sdpMid, sdpMLineIndex: sdpMLineIndex, to: remoteId)
            }
        }
    }

    func initiateConnection(to deviceId: String, using pc: PeerConnection) async throws {
        self.remoteDeviceId = deviceId
        self.peerConnection = pc
        pc.delegate = peerConnectionDelegate

        let offer = try await pc.createOffer()
        signalingClient.sendOffer(sdp: offer, to: deviceId)
        connectionState = .connecting
    }

    func acceptConnection(from deviceId: String, remoteSDP: String, using pc: PeerConnection) async throws {
        self.remoteDeviceId = deviceId
        self.peerConnection = pc
        pc.delegate = peerConnectionDelegate

        let answer = try await pc.createAnswer(remoteSDP: remoteSDP)
        signalingClient.sendAnswer(sdp: answer, to: deviceId)
        connectionState = .connecting
    }

    func handleRemoteAnswer(_ sdp: String) async throws {
        try await peerConnection?.setRemoteAnswer(sdp)
    }

    func handleRemoteICECandidate(_ candidate: String, sdpMid: String?, sdpMLineIndex: Int32) async throws {
        try await peerConnection?.addICECandidate(candidate, sdpMid: sdpMid, sdpMLineIndex: sdpMLineIndex)
    }

    func sendVideoFrame(_ frame: VideoFrameData) {
        peerConnection?.sendVideoFrame(frame)
        sentFrameCount += 1
    }

    func sendDataChannelMessage(_ data: Data) {
        peerConnection?.sendDataChannelMessage(data)
        dataChannelOpen = true
    }

    func disconnect() {
        if let remoteId = remoteDeviceId {
            signalingClient.sendCastEnd(sessionId: localDeviceId, to: remoteId)
        }
        peerConnection?.close()
        peerConnection = nil
        remoteDeviceId = nil
        connectionState = .closed
        isConnected = false
        dataChannelOpen = false
    }
}

private final class WebRTCPeerDelegate: PeerConnectionDelegate, @unchecked Sendable {
    var onStateChange: ((PeerConnectionState) -> Void)?
    var onVideoFrame: ((VideoFrameData) -> Void)?
    var onDataMessage: ((Data) -> Void)?
    var onICECandidate: ((String, String?, Int32) -> Void)?

    func peerConnection(_ pc: PeerConnection, didChangeState state: PeerConnectionState) {
        onStateChange?(state)
    }

    func peerConnection(_ pc: PeerConnection, didReceiveVideoFrame frame: VideoFrameData) {
        onVideoFrame?(frame)
    }

    func peerConnection(_ pc: PeerConnection, didReceiveDataChannelMessage data: Data) {
        onDataMessage?(data)
    }

    func peerConnection(_ pc: PeerConnection, didGenerateICECandidate candidate: String, sdpMid: String?, sdpMLineIndex: Int32) {
        onICECandidate?(candidate, sdpMid, sdpMLineIndex)
    }
}
