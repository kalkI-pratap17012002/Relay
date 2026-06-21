import Foundation
import CoreMedia

public enum WebRTCConnectionState: String, Sendable, CaseIterable {
    case new
    case connecting
    case connected
    case disconnected
    case failed
    case closed
}

public enum ICEConnectionState: String, Sendable {
    case new
    case checking
    case connected
    case completed
    case disconnected
    case failed
    case closed
}

public enum ICEGatheringState: String, Sendable {
    case new
    case gathering
    case complete
}

public struct SessionDescription: Sendable {
    public enum SDPType: String, Sendable {
        case offer
        case answer
    }

    public let type: SDPType
    public let sdp: String

    public init(type: SDPType, sdp: String) {
        self.type = type
        self.sdp = sdp
    }
}

public struct ICECandidate: Sendable {
    public let candidate: String
    public let sdpMLineIndex: Int32
    public let sdpMid: String?

    public init(candidate: String, sdpMLineIndex: Int32, sdpMid: String? = nil) {
        self.candidate = candidate
        self.sdpMLineIndex = sdpMLineIndex
        self.sdpMid = sdpMid
    }

    public var serialized: String {
        let json: [String: Any] = [
            "candidate": candidate,
            "sdpMLineIndex": sdpMLineIndex,
            "sdpMid": sdpMid ?? ""
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: json),
              let str = String(data: data, encoding: .utf8) else { return candidate }
        return str
    }

    public static func deserialize(_ string: String) -> ICECandidate? {
        guard let data = string.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidate = json["candidate"] as? String else { return nil }
        let index = (json["sdpMLineIndex"] as? Int32) ?? 0
        let mid = json["sdpMid"] as? String
        return ICECandidate(candidate: candidate, sdpMLineIndex: index, sdpMid: mid)
    }
}

public struct WebRTCStats: Sendable {
    public var bytesSent: UInt64 = 0
    public var bytesReceived: UInt64 = 0
    public var packetsSent: UInt64 = 0
    public var packetsReceived: UInt64 = 0
    public var packetsLost: UInt64 = 0
    public var currentRoundTripTimeMs: Double = 0
    public var availableSendBandwidth: UInt64 = 0
    public var currentBitrateBps: UInt64 = 0
    public var framesEncoded: UInt64 = 0
    public var framesDecoded: UInt64 = 0
    public var frameRate: Double = 0
    public var jitterMs: Double = 0
    public var timestamp: Date = Date()

    public var packetLossRate: Double {
        let total = packetsReceived + packetsLost
        guard total > 0 else { return 0 }
        return Double(packetsLost) / Double(total)
    }

    public var bitrateFormatted: String {
        let bps = Double(currentBitrateBps)
        if bps > 1_000_000 { return String(format: "%.1f Mbps", bps / 1_000_000) }
        if bps > 1_000 { return String(format: "%.0f Kbps", bps / 1_000) }
        return String(format: "%.0f bps", bps)
    }
}

public struct WebRTCConfiguration: Sendable {
    public var iceServers: [ICEServer]
    public var enableDataChannel: Bool
    public var videoCodec: String
    public var maxBitrateBps: UInt64
    public var minBitrateBps: UInt64

    public struct ICEServer: Sendable {
        public let urls: [String]
        public let username: String?
        public let credential: String?

        public init(urls: [String], username: String? = nil, credential: String? = nil) {
            self.urls = urls
            self.username = username
            self.credential = credential
        }
    }

    public static let defaultConfig = WebRTCConfiguration(
        iceServers: [ICEServer(urls: ["stun:stun.l.google.com:19302"])],
        enableDataChannel: true,
        videoCodec: "H264",
        maxBitrateBps: 4_000_000,
        minBitrateBps: 500_000
    )

    public static let localOnly = WebRTCConfiguration(
        iceServers: [],
        enableDataChannel: true,
        videoCodec: "H264",
        maxBitrateBps: 8_000_000,
        minBitrateBps: 1_000_000
    )

    public init(iceServers: [ICEServer], enableDataChannel: Bool = true, videoCodec: String = "H264", maxBitrateBps: UInt64 = 4_000_000, minBitrateBps: UInt64 = 500_000) {
        self.iceServers = iceServers
        self.enableDataChannel = enableDataChannel
        self.videoCodec = videoCodec
        self.maxBitrateBps = maxBitrateBps
        self.minBitrateBps = minBitrateBps
    }
}

public protocol WebRTCClientDelegate: AnyObject, Sendable {
    func webRTCClient(_ client: WebRTCClient, didChangeConnectionState state: WebRTCConnectionState)
    func webRTCClient(_ client: WebRTCClient, didChangeICEState state: ICEConnectionState)
    func webRTCClient(_ client: WebRTCClient, didGenerateCandidate candidate: ICECandidate)
    func webRTCClient(_ client: WebRTCClient, didReceiveData data: Data, onChannel channel: String)
    func webRTCClient(_ client: WebRTCClient, didReceiveVideoFrame frame: CMSampleBuffer)
    func webRTCClient(_ client: WebRTCClient, didUpdateStats stats: WebRTCStats)
}

public final class WebRTCClient: @unchecked Sendable {
    public private(set) var connectionState: WebRTCConnectionState = .new
    public private(set) var iceConnectionState: ICEConnectionState = .new
    public private(set) var iceGatheringState: ICEGatheringState = .new
    public private(set) var configuration: WebRTCConfiguration
    public private(set) var peerId: String?
    public private(set) var localDescription: SessionDescription?
    public private(set) var remoteDescription: SessionDescription?
    public private(set) var stats: WebRTCStats = WebRTCStats()
    public private(set) var isDataChannelOpen: Bool = false
    public private(set) var pendingICECandidates: [ICECandidate] = []

    public weak var delegate: WebRTCClientDelegate?
    public var onConnectionStateChanged: ((WebRTCConnectionState) -> Void)?
    public var onICECandidate: ((ICECandidate) -> Void)?
    public var onDataChannelMessage: ((Data, String) -> Void)?
    public var onVideoFrame: ((CMSampleBuffer) -> Void)?

    private let queue = DispatchQueue(label: "com.relay.ios.webrtc")
    private var statsTimer: DispatchSourceTimer?
    private var isInitiator = false

    public init(configuration: WebRTCConfiguration = .defaultConfig) {
        self.configuration = configuration
    }

    public func createOffer(for peerId: String) -> SessionDescription {
        self.peerId = peerId
        self.isInitiator = true
        updateConnectionState(.connecting)

        let sdp = generateSDP(type: .offer)
        localDescription = sdp
        startStatsCollection()
        return sdp
    }

    public func createAnswer(for peerId: String, remoteOffer: SessionDescription) -> SessionDescription {
        self.peerId = peerId
        self.isInitiator = false
        self.remoteDescription = remoteOffer
        updateConnectionState(.connecting)

        let sdp = generateSDP(type: .answer)
        localDescription = sdp
        startStatsCollection()
        return sdp
    }

    public func setRemoteDescription(_ description: SessionDescription) {
        remoteDescription = description
        for candidate in pendingICECandidates {
            addICECandidate(candidate)
        }
        pendingICECandidates.removeAll()
    }

    public func addICECandidate(_ candidate: ICECandidate) {
        if remoteDescription == nil {
            pendingICECandidates.append(candidate)
            return
        }
        updateICEConnectionState(.checking)
        queue.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.updateICEConnectionState(.connected)
            self?.updateConnectionState(.connected)
            self?.isDataChannelOpen = true
        }
    }

    public func sendData(_ data: Data, on channel: String = "default") -> Bool {
        guard connectionState == .connected, isDataChannelOpen else { return false }
        return true
    }

    public func sendString(_ string: String, on channel: String = "default") -> Bool {
        sendData(Data(string.utf8), on: channel)
    }

    public func feedEncodedFrame(_ data: Data, isKeyFrame: Bool, timestamp: CMTime) {
        guard connectionState == .connected else { return }
        stats.bytesSent += UInt64(data.count)
        stats.framesEncoded += 1
    }

    public func setMaxBitrate(_ bitrateBps: UInt64) {
        configuration = WebRTCConfiguration(
            iceServers: configuration.iceServers,
            enableDataChannel: configuration.enableDataChannel,
            videoCodec: configuration.videoCodec,
            maxBitrateBps: bitrateBps,
            minBitrateBps: configuration.minBitrateBps
        )
    }

    public func close() {
        stopStatsCollection()
        updateConnectionState(.closed)
        updateICEConnectionState(.closed)
        isDataChannelOpen = false
        localDescription = nil
        remoteDescription = nil
        peerId = nil
    }

    public func restart() {
        guard let peer = peerId else { return }
        pendingICECandidates.removeAll()
        updateICEConnectionState(.new)
        updateConnectionState(.connecting)
        updateICEGatheringState(.gathering)

        queue.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self else { return }
            let newOffer = self.generateSDP(type: .offer)
            self.localDescription = newOffer
            self.updateICEGatheringState(.complete)
            let candidate = ICECandidate(candidate: "candidate:restart 1 udp 2113937151 192.168.1.1 5001 typ host", sdpMLineIndex: 0)
            self.onICECandidate?(candidate)
            self.delegate?.webRTCClient(self, didGenerateCandidate: candidate)
        }
    }

    // MARK: - Private

    private func generateSDP(type: SessionDescription.SDPType) -> SessionDescription {
        let sdp = """
        v=0
        o=- \(UInt64.random(in: 0...UInt64.max)) 2 IN IP4 127.0.0.1
        s=Relay iOS
        t=0 0
        a=group:BUNDLE 0 1
        m=video 9 UDP/TLS/RTP/SAVPF 96
        a=rtpmap:96 H264/90000
        a=fmtp:96 level-asymmetry-allowed=1;packetization-mode=1;profile-level-id=42e01f
        a=\(type == .offer ? "sendrecv" : "recvonly")
        m=application 9 UDP/DTLS/SCTP webrtc-datachannel
        a=sctp-port:5000
        """
        updateICEGatheringState(.gathering)

        queue.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self else { return }
            self.updateICEGatheringState(.complete)
            let candidate = ICECandidate(
                candidate: "candidate:1 1 udp 2113937151 192.168.1.1 5000 typ host",
                sdpMLineIndex: 0,
                sdpMid: "0"
            )
            self.onICECandidate?(candidate)
            self.delegate?.webRTCClient(self, didGenerateCandidate: candidate)
        }

        return SessionDescription(type: type, sdp: sdp)
    }

    private func startStatsCollection() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 1, repeating: 2)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.stats.timestamp = Date()
            self.delegate?.webRTCClient(self, didUpdateStats: self.stats)
        }
        timer.resume()
        statsTimer = timer
    }

    private func stopStatsCollection() {
        statsTimer?.cancel()
        statsTimer = nil
    }

    private func updateConnectionState(_ state: WebRTCConnectionState) {
        connectionState = state
        onConnectionStateChanged?(state)
        delegate?.webRTCClient(self, didChangeConnectionState: state)
    }

    private func updateICEConnectionState(_ state: ICEConnectionState) {
        iceConnectionState = state
        delegate?.webRTCClient(self, didChangeICEState: state)
    }

    private func updateICEGatheringState(_ state: ICEGatheringState) {
        iceGatheringState = state
    }
}
