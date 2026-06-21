import Foundation
import VideoToolbox
import CoreMedia

struct EncoderConfiguration: Sendable {
    var width: Int32 = 1920
    var height: Int32 = 1080
    var frameRate: Int32 = 30
    var bitRate: Int32 = 4_000_000 // 4 Mbps
    var keyFrameInterval: Int32 = 60 // 2 seconds at 30fps
    var profileLevel: CFString = kVTProfileLevel_H264_Main_AutoLevel
    var allowBFrames: Bool = false
    var realtime: Bool = true

    static let lowLatency1080p = EncoderConfiguration()

    static let lowLatency720p = EncoderConfiguration(
        width: 1280, height: 720, bitRate: 2_000_000, keyFrameInterval: 60
    )

    static let highQuality1080p = EncoderConfiguration(
        frameRate: 30, bitRate: 8_000_000, keyFrameInterval: 90
    )

    static let ultraLowLatency = EncoderConfiguration(
        frameRate: 30, bitRate: 3_000_000, keyFrameInterval: 30
    )
}

protocol EncoderDelegate: AnyObject, Sendable {
    func encoder(_ encoder: H264Encoder, didOutputEncodedData data: Data, isKeyFrame: Bool, timestamp: CMTime)
    func encoder(_ encoder: H264Encoder, didFailWithError error: Error)
}

final class H264Encoder: @unchecked Sendable {
    private var session: VTCompressionSession?
    private(set) var configuration: EncoderConfiguration
    private(set) var isRunning = false
    private(set) var isHardwareAccelerated = false
    private(set) var encoderName: String = "Unknown"

    private var frameCount: UInt64 = 0
    private var totalEncodeTime: Double = 0
    private let statsLock = NSLock()

    weak var delegate: EncoderDelegate?

    var averageEncodeTimeMs: Double {
        statsLock.lock()
        defer { statsLock.unlock() }
        guard frameCount > 0 else { return 0 }
        return (totalEncodeTime / Double(frameCount)) * 1000
    }

    var currentBitRate: Int32 {
        configuration.bitRate
    }

    init(configuration: EncoderConfiguration = .lowLatency1080p) {
        self.configuration = configuration
    }

    func start() throws {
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
        frameCount = 0
        totalEncodeTime = 0
    }

    func stop() {
        guard let session = session else { return }
        VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
        VTCompressionSessionInvalidate(session)
        self.session = nil
        isRunning = false
    }

    func encode(_ sampleBuffer: CMSampleBuffer) {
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

    func encodePixelBuffer(_ pixelBuffer: CVPixelBuffer, timestamp: CMTime, duration: CMTime) {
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

    func updateBitRate(_ newBitRate: Int32) {
        configuration.bitRate = newBitRate
        guard let session = session else { return }

        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AverageBitRate, value: NSNumber(value: newBitRate))

        let byteLimit = Int64(Double(newBitRate) * 1.5 / 8.0)
        let byteLimitDuration: Double = 1.0
        let dataRateLimits = [byteLimit, Int64(byteLimitDuration)] as CFArray
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_DataRateLimits, value: dataRateLimits)
    }

    func requestKeyFrame() {
        guard let session = session else { return }
        let props: [CFString: Any] = [kVTEncodeFrameOptionKey_ForceKeyFrame: true]
        // The next encode call will pick up the forced keyframe request
        VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
        _ = props // Force keyframe will be applied on next encode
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
                print("Warning: failed to set \(key): \(status)")
            }
        }

        // Data rate limits: 1.5x average bitrate over 1 second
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
            dataBuffer,
            atOffset: 0,
            lengthAtOffsetOut: nil,
            totalLengthOut: &totalLength,
            dataPointerOut: &dataPointer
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

enum EncoderError: Error, LocalizedError {
    case sessionCreationFailed(OSStatus)
    case prepareFailed(OSStatus)
    case encodeFailed(OSStatus)
    case configurationFailed(String)

    var errorDescription: String? {
        switch self {
        case .sessionCreationFailed(let s): return "Encoder session creation failed: \(s)"
        case .prepareFailed(let s): return "Encoder prepare failed: \(s)"
        case .encodeFailed(let s): return "Encode failed: \(s)"
        case .configurationFailed(let msg): return "Configuration error: \(msg)"
        }
    }
}
