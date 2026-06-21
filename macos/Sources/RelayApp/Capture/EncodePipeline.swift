import Foundation
import CoreMedia
import Combine

@MainActor
final class EncodePipeline: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var isHardwareAccelerated = false
    @Published private(set) var encoderName = "Not started"
    @Published private(set) var frameRate: Double = 0
    @Published private(set) var averageEncodeTimeMs: Double = 0
    @Published private(set) var currentBitRate: Int32 = 0
    @Published private(set) var currentThermalState: String = "nominal"

    private let screenCapture: ScreenCapture
    private let encoder: H264Encoder
    private let captureDelegate: PipelineCaptureDelegate
    private var statsTimer: Timer?

    var onEncodedFrame: ((Data, Bool, CMTime) -> Void)?

    init(screenCapture: ScreenCapture) {
        self.screenCapture = screenCapture
        self.encoder = H264Encoder()
        self.captureDelegate = PipelineCaptureDelegate()

        captureDelegate.onSampleBuffer = { [weak self] buffer in
            self?.encoder.encode(buffer)
        }

        let encoderDelegate = PipelineEncoderDelegate()
        encoderDelegate.onEncoded = { [weak self] data, isKey, ts in
            Task { @MainActor in
                self?.onEncodedFrame?(data, isKey, ts)
            }
        }
        encoder.delegate = encoderDelegate
        self.captureDelegate.encoderDelegate = encoderDelegate
    }

    func start(config: EncoderConfiguration = .lowLatency1080p) async throws {
        guard !isRunning else { return }

        try encoder.start()
        screenCapture.delegate = captureDelegate

        await screenCapture.startCapture(config: CaptureConfiguration(
            width: Int(config.width),
            height: Int(config.height),
            frameRate: Int(config.frameRate)
        ))

        isRunning = true
        isHardwareAccelerated = encoder.isHardwareAccelerated
        encoderName = encoder.encoderName
        currentBitRate = encoder.currentBitRate

        startStatsTimer()
    }

    func stop() {
        screenCapture.stopCapture()
        encoder.stop()
        statsTimer?.invalidate()
        statsTimer = nil
        isRunning = false
    }

    func updateBitRate(_ bitRate: Int32) {
        encoder.updateBitRate(bitRate)
        currentBitRate = bitRate
    }

    func requestKeyFrame() {
        encoder.requestKeyFrame()
    }

    func adaptToThermalState() {
        let thermal = ProcessInfo.processInfo.thermalState
        currentThermalState = switch thermal {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }

        switch thermal {
        case .serious:
            updateBitRate(1_500_000)
        case .critical:
            updateBitRate(800_000)
        default:
            break
        }
    }

    private func startStatsTimer() {
        statsTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                self.frameRate = self.screenCapture.currentFrameRate
                self.averageEncodeTimeMs = self.encoder.averageEncodeTimeMs
                self.currentBitRate = self.encoder.currentBitRate
                self.adaptToThermalState()
            }
        }
    }
}

private final class PipelineCaptureDelegate: CaptureDelegate, @unchecked Sendable {
    var onSampleBuffer: ((CMSampleBuffer) -> Void)?
    var encoderDelegate: PipelineEncoderDelegate?

    func captureDidOutputSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
        onSampleBuffer?(sampleBuffer)
    }

    func captureDidStop(with error: Error?) {
        if let error = error {
            print("Capture stopped with error: \(error)")
        }
    }
}

private final class PipelineEncoderDelegate: EncoderDelegate, @unchecked Sendable {
    var onEncoded: ((Data, Bool, CMTime) -> Void)?

    func encoder(_ encoder: H264Encoder, didOutputEncodedData data: Data, isKeyFrame: Bool, timestamp: CMTime) {
        onEncoded?(data, isKeyFrame, timestamp)
    }

    func encoder(_ encoder: H264Encoder, didFailWithError error: Error) {
        print("Encoder error: \(error)")
    }
}
