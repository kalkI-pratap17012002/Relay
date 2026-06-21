import Foundation
import VideoToolbox
import CoreMedia

public struct EncoderConfiguration: Sendable {
    public var width: Int32 = 1920
    public var height: Int32 = 1080
    public var frameRate: Int32 = 30
    public var bitRate: Int32 = 4_000_000
    public var keyFrameInterval: Int32 = 60
    public var profileLevel: CFString = kVTProfileLevel_H264_Main_AutoLevel
    public var allowBFrames: Bool = false
    public var realtime: Bool = true

    public static let lowLatency1080p = EncoderConfiguration()

    public static let lowLatency720p = EncoderConfiguration(
        width: 1280, height: 720, bitRate: 2_000_000, keyFrameInterval: 60
    )

    public static let iOSDefault = EncoderConfiguration(
        width: 1280, height: 720, bitRate: 2_000_000, keyFrameInterval: 60
    )

    public static let iOSThermalReduced = EncoderConfiguration(
        width: 854, height: 480, frameRate: 24, bitRate: 1_000_000, keyFrameInterval: 48
    )

    public static let ultraLowLatency = EncoderConfiguration(
        width: 1920, height: 1080, frameRate: 30,
        bitRate: 3_000_000, keyFrameInterval: 30,
        profileLevel: kVTProfileLevel_H264_Main_AutoLevel,
        allowBFrames: false, realtime: true
    )

    public init(
        width: Int32 = 1920, height: Int32 = 1080, frameRate: Int32 = 30,
        bitRate: Int32 = 4_000_000, keyFrameInterval: Int32 = 60,
        profileLevel: CFString = kVTProfileLevel_H264_Main_AutoLevel,
        allowBFrames: Bool = false, realtime: Bool = true
    ) {
        self.width = width
        self.height = height
        self.frameRate = frameRate
        self.bitRate = bitRate
        self.keyFrameInterval = keyFrameInterval
        self.profileLevel = profileLevel
        self.allowBFrames = allowBFrames
        self.realtime = realtime
    }
}

public protocol EncoderDelegate: AnyObject, Sendable {
    func encoder(_ encoder: H264Encoder, didOutputEncodedData data: Data, isKeyFrame: Bool, timestamp: CMTime)
    func encoder(_ encoder: H264Encoder, didFailWithError error: Error)
}

public final class H264Encoder: @unchecked Sendable {
    private var session: VTCompressionSession?
    public private(set) var configuration: EncoderConfiguration
    public private(set) var isRunning = false
    public private(set) var isHardwareAccelerated = false
    public private(set) var encoderName: String = "Unknown"

    private var frameCount: UInt64 = 0
    private var totalEncodeTime: Double = 0
    private let statsLock = NSLock()

    public weak var delegate: EncoderDelegate?

    public var averageEncodeTimeMs: Double {
        statsLock.lock()
        defer { statsLock.unlock() }
        guard frameCount > 0 else { return 0 }
        return (totalEncodeTime / Double(frameCount)) * 1000
    }

    public var currentBitRate: Int32 {
        configuration.bitRate
    }

    public var encodedFrameCount: UInt64 {
        statsLock.lock()
        defer { statsLock.unlock() }
        return frameCount
    }

    public init(configuration: EncoderConfiguration = .lowLatency1080p) {
        self.configuration = configuration
    }

    public func start() throws {
        guard !isRunning else { return }

        var session: VTCompressionSession?

        let callback: VTCompressionOutputCallback = { refcon, _, status, flags, sampleBuffer in
            guard let refcon = refcon else { return }
            let encoder = Unmanaged<H264Encoder>.fromOpaque(refcon).takeUnretainedValue()
            encoder.handleEncodedFrame(status: status, flags: flags, sampleBuffer: sampleBuffer)
        }

        let status = VTCompressionSessionCreate(
            allocator: nil,
            width: configuration.width,
            height: configuration.height,
            codecType: kCMVideoCodecType_H264,
            encoderSpecification: [
                kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder: true
            ] as CFDictionary,
            imageBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
            ] as CFDictionary,
            compressedDataAllocator: nil,
            outputCallback: callback,
            refcon: Unmanaged.passUnretained(self).toOpaque(),
            compressionSessionOut: &session
        )

        guard status == noErr, let session = session else {
            throw EncoderError.sessionCreationFailed(status)
        }

        self.session = session
        try configureSession(session)
        queryEncoderInfo(session)

        let prepareStatus = VTCompressionSessionPrepareToEncodeFrames(session)
        guard prepareStatus == noErr else {
            throw EncoderError.prepareFailed(prepareStatus)
        }

        isRunning = true
        statsLock.lock()
        frameCount = 0
        totalEncodeTime = 0
        statsLock.unlock()
    }

    public func stop() {
        guard let session = session else { return }
        VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
        VTCompressionSessionInvalidate(session)
        self.session = nil
        isRunning = false
    }

    public func encode(_ sampleBuffer: CMSampleBuffer) {
        guard isRunning, let session = session else { return }
        guard let pixelBuffer = sampleBuffer.imageBuffer else { return }

        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let duration = CMSampleBufferGetDuration(sampleBuffer)
        let encodeStart = CFAbsoluteTimeGetCurrent()

        let status = VTCompressionSessionEncodeFrame(
            session,
            imageBuffer: pixelBuffer,
            presentationTimeStamp: timestamp,
            duration: duration,
            frameProperties: nil,
            sourceFrameRefcon: nil,
            infoFlagsOut: nil
        )

        if status == noErr {
            statsLock.lock()
            totalEncodeTime += CFAbsoluteTimeGetCurrent() - encodeStart
            statsLock.unlock()
        }
    }

    public func encodePixelBuffer(_ pixelBuffer: CVPixelBuffer, timestamp: CMTime, duration: CMTime) {
        guard isRunning, let session = session else { return }

        let status = VTCompressionSessionEncodeFrame(
            session,
            imageBuffer: pixelBuffer,
            presentationTimeStamp: timestamp,
            duration: duration,
            frameProperties: nil,
            sourceFrameRefcon: nil,
            infoFlagsOut: nil
        )

        if status != noErr {
            delegate?.encoder(self, didFailWithError: EncoderError.encodeFailed(status))
        }
    }

    public func updateBitRate(_ newBitRate: Int32) {
        configuration = EncoderConfiguration(
            width: configuration.width,
            height: configuration.height,
            frameRate: configuration.frameRate,
            bitRate: newBitRate,
            keyFrameInterval: configuration.keyFrameInterval,
            profileLevel: configuration.profileLevel,
            allowBFrames: configuration.allowBFrames,
            realtime: configuration.realtime
        )
        guard let session = session else { return }
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AverageBitRate, value: NSNumber(value: newBitRate))
    }

    public func requestKeyFrame() {
        guard let session = session else { return }
        VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
    }

    // MARK: - Private

    private func configureSession(_ session: VTCompressionSession) throws {
        let props: [(CFString, Any)] = [
            (kVTCompressionPropertyKey_RealTime, configuration.realtime),
            (kVTCompressionPropertyKey_ProfileLevel, configuration.profileLevel),
            (kVTCompressionPropertyKey_AverageBitRate, configuration.bitRate),
            (kVTCompressionPropertyKey_MaxKeyFrameInterval, configuration.keyFrameInterval),
            (kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration, Double(configuration.keyFrameInterval) / Double(configuration.frameRate)),
            (kVTCompressionPropertyKey_AllowFrameReordering, configuration.allowBFrames),
            (kVTCompressionPropertyKey_ExpectedFrameRate, configuration.frameRate),
        ]

        for (key, value) in props {
            let cfValue: CFTypeRef
            if let boolVal = value as? Bool {
                cfValue = boolVal as CFBoolean
            } else if let intVal = value as? Int32 {
                cfValue = NSNumber(value: intVal)
            } else if let doubleVal = value as? Double {
                cfValue = NSNumber(value: doubleVal)
            } else if value is CFString {
                cfValue = value as CFTypeRef
            } else {
                continue
            }

            let status = VTSessionSetProperty(session, key: key, value: cfValue)
            if status != noErr {
                print("[H264Encoder] Warning: failed to set \(key): \(status)")
            }
        }

        let byteLimit = Int64(Double(configuration.bitRate) * 1.5 / 8.0)
        let limits = [byteLimit, 1] as CFArray
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_DataRateLimits, value: limits)
    }

    private func queryEncoderInfo(_ session: VTCompressionSession) {
        var usingHardware: CFBoolean = false as CFBoolean
        let hwStatus = VTSessionCopyProperty(
            session,
            key: kVTCompressionPropertyKey_UsingHardwareAcceleratedVideoEncoder,
            allocator: nil,
            valueOut: &usingHardware
        )
        if hwStatus == noErr {
            isHardwareAccelerated = CFBooleanGetValue(usingHardware)
        }

        var nameRef: CFString?
        let nameStatus = VTSessionCopyProperty(
            session,
            key: kVTCompressionPropertyKey_EncoderID,
            allocator: nil,
            valueOut: &nameRef
        )
        if nameStatus == noErr, let name = nameRef {
            encoderName = name as String
        }
    }

    private func handleEncodedFrame(status: OSStatus, flags: VTEncodeInfoFlags, sampleBuffer: CMSampleBuffer?) {
        guard status == noErr else {
            delegate?.encoder(self, didFailWithError: EncoderError.encodeFailed(status))
            return
        }
        guard let sampleBuffer = sampleBuffer else { return }
        guard flags.intersection(.frameDropped).isEmpty else { return }

        statsLock.lock()
        frameCount += 1
        statsLock.unlock()

        let isKeyFrame = !sampleBuffer.isNotSync
        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)

        guard let dataBuffer = sampleBuffer.dataBuffer else { return }
        var totalLength: Int = 0
        var dataPointer: UnsafeMutablePointer<Int8>?
        let getStatus = CMBlockBufferGetDataPointer(
            dataBuffer, atOffset: 0, lengthAtOffsetOut: nil,
            totalLengthOut: &totalLength, dataPointerOut: &dataPointer
        )
        guard getStatus == noErr, let pointer = dataPointer else { return }
        let encodedData = Data(bytes: pointer, count: totalLength)

        delegate?.encoder(self, didOutputEncodedData: encodedData, isKeyFrame: isKeyFrame, timestamp: timestamp)
    }
}

private extension CMSampleBuffer {
    var isNotSync: Bool {
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(self, createIfNecessary: false) as? [[CFString: Any]],
              let first = attachments.first else {
            return false
        }
        return first[kCMSampleAttachmentKey_NotSync] as? Bool ?? false
    }
}

public enum EncoderError: Error, LocalizedError {
    case sessionCreationFailed(OSStatus)
    case prepareFailed(OSStatus)
    case encodeFailed(OSStatus)
    case configurationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .sessionCreationFailed(let s): return "Encoder session creation failed: \(s)"
        case .prepareFailed(let s): return "Encoder prepare failed: \(s)"
        case .encodeFailed(let s): return "Encode failed: \(s)"
        case .configurationFailed(let msg): return "Configuration error: \(msg)"
        }
    }
}

/// iOS-specific encode pipeline that handles thermal throttling
public final class iOSEncodePipeline: @unchecked Sendable {
    public private(set) var isRunning = false
    public private(set) var currentThermalState: String = "nominal"

    private let encoder: H264Encoder
    private let capture: iOSScreenCapture
    private var thermalObserver: NSObjectProtocol?

    public var onEncodedFrame: ((Data, Bool, CMTime) -> Void)?

    public init(capture: iOSScreenCapture, encoderConfig: EncoderConfiguration = .iOSDefault) {
        self.capture = capture
        self.encoder = H264Encoder(configuration: encoderConfig)
    }

    public func start() throws {
        guard !isRunning else { return }

        let encoderDelegate = PipelineEncoderDelegate()
        encoderDelegate.onEncoded = { [weak self] data, isKey, ts in
            self?.onEncodedFrame?(data, isKey, ts)
        }
        encoder.delegate = encoderDelegate

        try encoder.start()
        isRunning = true
        startThermalMonitoring()
    }

    public func stop() {
        encoder.stop()
        isRunning = false
        stopThermalMonitoring()
    }

    public func feedSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
        guard isRunning else { return }
        encoder.encode(sampleBuffer)
    }

    public var isHardwareAccelerated: Bool { encoder.isHardwareAccelerated }
    public var encoderName: String { encoder.encoderName }
    public var averageEncodeTimeMs: Double { encoder.averageEncodeTimeMs }
    public var currentBitRate: Int32 { encoder.currentBitRate }
    public var encodedFrameCount: UInt64 { encoder.encodedFrameCount }

    public func updateBitRate(_ bitRate: Int32) {
        encoder.updateBitRate(bitRate)
    }

    private func startThermalMonitoring() {
        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleThermalStateChange()
        }
        handleThermalStateChange()
    }

    private func stopThermalMonitoring() {
        if let observer = thermalObserver {
            NotificationCenter.default.removeObserver(observer)
            thermalObserver = nil
        }
    }

    private func handleThermalStateChange() {
        let state = ProcessInfo.processInfo.thermalState
        switch state {
        case .nominal:
            currentThermalState = "nominal"
        case .fair:
            currentThermalState = "fair"
        case .serious:
            currentThermalState = "serious"
            encoder.updateBitRate(1_500_000)
        case .critical:
            currentThermalState = "critical"
            encoder.updateBitRate(800_000)
        @unknown default:
            currentThermalState = "unknown"
        }
    }
}

private final class PipelineEncoderDelegate: EncoderDelegate, @unchecked Sendable {
    var onEncoded: ((Data, Bool, CMTime) -> Void)?

    func encoder(_ encoder: H264Encoder, didOutputEncodedData data: Data, isKeyFrame: Bool, timestamp: CMTime) {
        onEncoded?(data, isKeyFrame, timestamp)
    }

    func encoder(_ encoder: H264Encoder, didFailWithError error: Error) {
        print("[iOSEncodePipeline] Encoder error: \(error)")
    }
}
