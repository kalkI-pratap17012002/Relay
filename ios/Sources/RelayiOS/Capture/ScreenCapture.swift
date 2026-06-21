import Foundation
import CoreMedia

public enum CaptureMode: String, CaseIterable, Sendable {
    case broadcastExtension = "System-wide (Broadcast Extension)"
    case inApp = "In-App Only"
}

public struct CaptureConfiguration: Sendable {
    public var width: Int = 1920
    public var height: Int = 1080
    public var frameRate: Int = 30
    public var captureMode: CaptureMode = .inApp

    public static let defaultConfig = CaptureConfiguration()
    public static let lowPower = CaptureConfiguration(width: 1280, height: 720, frameRate: 30)

    public init(width: Int = 1920, height: Int = 1080, frameRate: Int = 30, captureMode: CaptureMode = .inApp) {
        self.width = width
        self.height = height
        self.frameRate = frameRate
        self.captureMode = captureMode
    }
}

public enum CaptureState: Equatable, Sendable {
    case idle
    case preparing
    case capturing
    case paused
    case stopped
    case failed(String)

    public static func == (lhs: CaptureState, rhs: CaptureState) -> Bool {
        switch (lhs, rhs) {
        case (.idle, .idle), (.preparing, .preparing), (.capturing, .capturing),
             (.paused, .paused), (.stopped, .stopped):
            return true
        case (.failed(let a), .failed(let b)):
            return a == b
        default:
            return false
        }
    }
}

public protocol CaptureDelegate: AnyObject, Sendable {
    func captureDidOutputSampleBuffer(_ sampleBuffer: CMSampleBuffer)
    func captureDidChangeState(_ state: CaptureState)
    func captureDidStop(with error: Error?)
}

public final class iOSScreenCapture: @unchecked Sendable {
    public private(set) var state: CaptureState = .idle
    public private(set) var configuration: CaptureConfiguration = .defaultConfig
    public private(set) var currentFrameRate: Double = 0
    public private(set) var frameCount: UInt64 = 0
    public private(set) var captureStartTime: Date?
    public var onStateChanged: ((CaptureState) -> Void)?

    public weak var delegate: CaptureDelegate?

    private var frameCountStart: Date = Date()
    private var intervalFrameCount: UInt64 = 0

    #if os(iOS)
    private var screenRecorder: RPScreenRecorder?
    #endif

    public init() {}

    public func startCapture(config: CaptureConfiguration = .defaultConfig) {
        self.configuration = config
        state = .preparing
        onStateChanged?(state)

        #if os(iOS)
        startReplayKitCapture()
        #else
        // On macOS builds, simulate capture state for testing
        state = .capturing
        onStateChanged?(state)
        captureStartTime = Date()
        frameCountStart = Date()
        #endif
    }

    public func stopCapture() {
        #if os(iOS)
        RPScreenRecorder.shared().stopCapture { [weak self] error in
            guard let self else { return }
            self.state = .stopped
            self.onStateChanged?(self.state)
            self.delegate?.captureDidStop(with: error)
        }
        #else
        state = .stopped
        onStateChanged?(state)
        delegate?.captureDidStop(with: nil)
        #endif
    }

    public func pauseCapture() {
        state = .paused
        onStateChanged?(state)
    }

    public func resumeCapture() {
        state = .capturing
        onStateChanged?(state)
    }

    public var isCapturing: Bool {
        state == .capturing
    }

    public var captureUptime: TimeInterval {
        guard let start = captureStartTime else { return 0 }
        return Date().timeIntervalSince(start)
    }

    /// Called by the capture pipeline (ReplayKit or test harness) to process a frame
    public func processSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
        guard state == .capturing else { return }

        frameCount += 1
        intervalFrameCount += 1

        let elapsed = Date().timeIntervalSince(frameCountStart)
        if elapsed >= 1.0 {
            currentFrameRate = Double(intervalFrameCount) / elapsed
            intervalFrameCount = 0
            frameCountStart = Date()
        }

        delegate?.captureDidOutputSampleBuffer(sampleBuffer)
    }

    #if os(iOS)
    private func startReplayKitCapture() {
        let recorder = RPScreenRecorder.shared()

        guard recorder.isAvailable else {
            state = .failed("Screen recording is not available")
            onStateChanged?(state)
            return
        }

        recorder.startCapture(handler: { [weak self] sampleBuffer, bufferType, error in
            guard let self else { return }
            if let error {
                self.state = .failed(error.localizedDescription)
                self.onStateChanged?(self.state)
                return
            }
            guard bufferType == .video else { return }
            self.processSampleBuffer(sampleBuffer)
        }) { [weak self] error in
            guard let self else { return }
            if let error {
                self.state = .failed(error.localizedDescription)
                self.onStateChanged?(self.state)
            } else {
                self.state = .capturing
                self.onStateChanged?(self.state)
                self.captureStartTime = Date()
                self.frameCountStart = Date()
            }
        }
    }
    #endif
}

/// Receives frames from the Broadcast Upload Extension via App Group shared memory
public final class BroadcastReceiver: @unchecked Sendable {
    public private(set) var isReceiving = false
    public var onSampleBuffer: ((CMSampleBuffer) -> Void)?

    public let appGroupId: String

    public init(appGroupId: String = "group.com.relay.ios") {
        self.appGroupId = appGroupId
    }

    public func startReceiving() {
        isReceiving = true
    }

    public func stopReceiving() {
        isReceiving = false
    }

    public func receiveSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
        guard isReceiving else { return }
        onSampleBuffer?(sampleBuffer)
    }
}
