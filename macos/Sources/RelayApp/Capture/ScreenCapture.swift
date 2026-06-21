import Foundation
import ScreenCaptureKit
import CoreMedia
import Combine

enum CaptureMode: String, CaseIterable, Sendable {
    case fullDisplay = "Full Display"
    case singleWindow = "Single Window"
}

struct CaptureConfiguration: Sendable {
    var width: Int = 1920
    var height: Int = 1080
    var frameRate: Int = 30
    var showsCursor: Bool = true
    var captureMode: CaptureMode = .fullDisplay

    static let defaultConfig = CaptureConfiguration()
    static let highFrameRate = CaptureConfiguration(frameRate: 60)
}

protocol CaptureDelegate: AnyObject, Sendable {
    func captureDidOutputSampleBuffer(_ sampleBuffer: CMSampleBuffer)
    func captureDidStop(with error: Error?)
}

@MainActor
final class ScreenCapture: NSObject, ObservableObject {
    @Published private(set) var isCapturing = false
    @Published private(set) var permissionGranted = false
    @Published private(set) var availableDisplays: [SCDisplay] = []
    @Published private(set) var availableWindows: [SCWindow] = []
    @Published private(set) var currentFrameRate: Double = 0
    @Published private(set) var captureError: String?

    private var stream: SCStream?
    private var streamOutput: StreamOutput?
    private var configuration: CaptureConfiguration = .defaultConfig
    private var frameCount: UInt64 = 0
    private var frameCountStart: Date = Date()

    weak var delegate: CaptureDelegate?

    override init() {
        super.init()
    }

    func checkPermission() async {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            permissionGranted = true
            availableDisplays = content.displays
            availableWindows = content.windows.filter { $0.isOnScreen && $0.frame.width > 100 }
        } catch {
            permissionGranted = false
            captureError = "Screen Recording permission required. Open System Settings > Privacy & Security > Screen Recording."
        }
    }

    func refreshContent() async {
        guard permissionGranted else { return }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            availableDisplays = content.displays
            availableWindows = content.windows.filter { $0.isOnScreen && $0.frame.width > 100 }
        } catch {
            captureError = "Failed to refresh content: \(error.localizedDescription)"
        }
    }

    func startCapture(
        display: SCDisplay? = nil,
        window: SCWindow? = nil,
        config: CaptureConfiguration = .defaultConfig
    ) async {
        guard permissionGranted else {
            captureError = "Screen Recording permission not granted"
            return
        }

        self.configuration = config
        stopCapture()

        do {
            let filter: SCContentFilter
            if let window = window {
                filter = SCContentFilter(desktopIndependentWindow: window)
            } else {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                let targetDisplay = display ?? content.displays.first!
                filter = SCContentFilter(display: targetDisplay, excludingApplications: [], exceptingWindows: [])
            }

            let streamConfig = SCStreamConfiguration()
            streamConfig.width = config.width
            streamConfig.height = config.height
            streamConfig.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(config.frameRate))
            streamConfig.showsCursor = config.showsCursor
            streamConfig.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange // NV12
            streamConfig.queueDepth = 5

            let stream = SCStream(filter: filter, configuration: streamConfig, delegate: nil)
            self.stream = stream

            let output = StreamOutput { [weak self] sampleBuffer in
                Task { @MainActor in
                    self?.handleFrame(sampleBuffer)
                }
            }
            self.streamOutput = output

            try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: .global(qos: .userInteractive))
            try await stream.startCapture()

            isCapturing = true
            captureError = nil
            frameCount = 0
            frameCountStart = Date()
        } catch {
            captureError = "Capture failed: \(error.localizedDescription)"
            isCapturing = false
        }
    }

    func stopCapture() {
        guard let stream = stream else { return }
        Task {
            try? await stream.stopCapture()
        }
        self.stream = nil
        self.streamOutput = nil
        isCapturing = false
        currentFrameRate = 0
    }

    func updateConfiguration(_ config: CaptureConfiguration) {
        self.configuration = config
        guard let stream = stream else { return }

        let streamConfig = SCStreamConfiguration()
        streamConfig.width = config.width
        streamConfig.height = config.height
        streamConfig.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(config.frameRate))
        streamConfig.showsCursor = config.showsCursor

        Task {
            try? await stream.updateConfiguration(streamConfig)
        }
    }

    private func handleFrame(_ sampleBuffer: CMSampleBuffer) {
        frameCount += 1
        let elapsed = Date().timeIntervalSince(frameCountStart)
        if elapsed >= 1.0 {
            currentFrameRate = Double(frameCount) / elapsed
            frameCount = 0
            frameCountStart = Date()
        }
        delegate?.captureDidOutputSampleBuffer(sampleBuffer)
    }
}

private final class StreamOutput: NSObject, SCStreamOutput, @unchecked Sendable {
    private let handler: (CMSampleBuffer) -> Void

    init(handler: @escaping (CMSampleBuffer) -> Void) {
        self.handler = handler
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen else { return }
        guard sampleBuffer.isValid else { return }
        handler(sampleBuffer)
    }
}
