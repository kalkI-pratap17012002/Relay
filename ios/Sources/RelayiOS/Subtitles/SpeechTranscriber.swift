import Foundation
#if canImport(Speech)
import Speech
#endif

public enum TranscriberState: String, Sendable {
    case idle
    case preparing
    case transcribing
    case paused
    case stopped
    case failed
    case unavailable
}

public struct TranscriptionResult: Sendable {
    public let text: String
    public let isFinal: Bool
    public let confidence: Float
    public let timestamp: TimeInterval
    public let language: String

    public init(text: String, isFinal: Bool, confidence: Float = 1.0, timestamp: TimeInterval = 0, language: String = "en-US") {
        self.text = text
        self.isFinal = isFinal
        self.confidence = confidence
        self.timestamp = timestamp
        self.language = language
    }
}

public protocol SpeechTranscriberDelegate: AnyObject, Sendable {
    func transcriber(_ transcriber: SpeechTranscriber, didChangeState state: TranscriberState)
    func transcriber(_ transcriber: SpeechTranscriber, didProduceResult result: TranscriptionResult)
    func transcriber(_ transcriber: SpeechTranscriber, didProduceCue cue: SubtitleCue)
    func transcriber(_ transcriber: SpeechTranscriber, didFailWithError error: Error)
}

public final class SpeechTranscriber: @unchecked Sendable {
    public private(set) var state: TranscriberState = .idle
    public private(set) var language: String
    public private(set) var transcriptionCount: UInt64 = 0
    public private(set) var cueCount: UInt64 = 0
    public private(set) var startTime: Date?

    public weak var delegate: SpeechTranscriberDelegate?
    public var onStateChanged: ((TranscriberState) -> Void)?
    public var onTranscription: ((TranscriptionResult) -> Void)?
    public var onCue: ((SubtitleCue) -> Void)?

    private var cueStartTime: TimeInterval = 0
    private var pendingText: String = ""
    private let cueInterval: TimeInterval = 3.0

    #if canImport(Speech) && os(iOS)
    private var recognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var audioEngine: AVAudioEngine?
    #endif

    public static var supportedLanguages: [String] {
        #if canImport(Speech) && os(iOS)
        return SFSpeechRecognizer.supportedLocales().map { $0.identifier }
        #else
        return ["en-US", "en-GB", "es-ES", "fr-FR", "de-DE", "ja-JP", "zh-CN", "ko-KR", "it-IT", "pt-BR"]
        #endif
    }

    public init(language: String = "en-US") {
        self.language = language
    }

    public static func requestPermission(completion: @escaping (Bool) -> Void) {
        #if canImport(Speech) && os(iOS)
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                completion(status == .authorized)
            }
        }
        #else
        completion(true)
        #endif
    }

    public static var isAvailable: Bool {
        #if canImport(Speech) && os(iOS)
        return SFSpeechRecognizer(locale: Locale(identifier: "en-US"))?.isAvailable ?? false
        #else
        return true
        #endif
    }

    public func startTranscription() {
        guard state == .idle || state == .stopped else { return }
        updateState(.preparing)
        startTime = Date()
        cueStartTime = 0
        pendingText = ""

        #if canImport(Speech) && os(iOS)
        startIOSTranscription()
        #else
        updateState(.transcribing)
        #endif
    }

    public func stopTranscription() {
        flushPendingCue()

        #if canImport(Speech) && os(iOS)
        stopIOSTranscription()
        #endif

        updateState(.stopped)
    }

    public func pauseTranscription() {
        guard state == .transcribing else { return }
        #if canImport(Speech) && os(iOS)
        audioEngine?.pause()
        #endif
        updateState(.paused)
    }

    public func resumeTranscription() {
        guard state == .paused else { return }
        #if canImport(Speech) && os(iOS)
        try? audioEngine?.start()
        #endif
        updateState(.transcribing)
    }

    public func processText(_ text: String, isFinal: Bool) {
        let elapsed = startTime.map { Date().timeIntervalSince($0) } ?? 0
        let result = TranscriptionResult(
            text: text,
            isFinal: isFinal,
            timestamp: elapsed,
            language: language
        )

        transcriptionCount += 1
        onTranscription?(result)
        delegate?.transcriber(self, didProduceResult: result)

        if isFinal {
            let cue = SubtitleCue(
                startTime: cueStartTime,
                endTime: elapsed,
                text: text,
                language: language
            )
            cueCount += 1
            cueStartTime = elapsed
            onCue?(cue)
            delegate?.transcriber(self, didProduceCue: cue)
            pendingText = ""
        } else {
            pendingText = text
        }
    }

    public func changeLanguage(_ newLanguage: String) {
        let wasTranscribing = state == .transcribing
        if wasTranscribing { stopTranscription() }
        language = newLanguage
        if wasTranscribing { startTranscription() }
    }

    public var isTranscribing: Bool { state == .transcribing }
    public var uptime: TimeInterval { startTime.map { Date().timeIntervalSince($0) } ?? 0 }

    // MARK: - iOS Speech Framework

    #if canImport(Speech) && os(iOS)
    private func startIOSTranscription() {
        let locale = Locale(identifier: language)
        recognizer = SFSpeechRecognizer(locale: locale)

        guard let recognizer, recognizer.isAvailable else {
            updateState(.unavailable)
            return
        }

        recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        guard let request = recognitionRequest else {
            updateState(.failed)
            return
        }

        request.shouldReportPartialResults = true
        if #available(iOS 16, *) {
            request.addsPunctuation = true
        }

        audioEngine = AVAudioEngine()
        guard let engine = audioEngine else {
            updateState(.failed)
            return
        }

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            if let error {
                self.delegate?.transcriber(self, didFailWithError: error)
                self.updateState(.failed)
                return
            }
            if let result {
                let text = result.bestTranscription.formattedString
                self.processText(text, isFinal: result.isFinal)
            }
        }

        let inputNode = engine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.recognitionRequest?.append(buffer)
        }

        do {
            engine.prepare()
            try engine.start()
            updateState(.transcribing)
        } catch {
            delegate?.transcriber(self, didFailWithError: error)
            updateState(.failed)
        }
    }

    private func stopIOSTranscription() {
        audioEngine?.stop()
        audioEngine?.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        audioEngine = nil
        recognitionRequest = nil
        recognitionTask = nil
    }
    #endif

    // MARK: - Private

    private func flushPendingCue() {
        guard !pendingText.isEmpty else { return }
        let elapsed = startTime.map { Date().timeIntervalSince($0) } ?? 0
        let cue = SubtitleCue(
            startTime: cueStartTime,
            endTime: elapsed,
            text: pendingText,
            language: language
        )
        cueCount += 1
        onCue?(cue)
        delegate?.transcriber(self, didProduceCue: cue)
        pendingText = ""
    }

    private func updateState(_ newState: TranscriberState) {
        state = newState
        onStateChanged?(newState)
        delegate?.transcriber(self, didChangeState: newState)
    }
}

public enum TranscriberError: Error, LocalizedError {
    case permissionDenied
    case languageNotSupported(String)
    case audioSetupFailed
    case recognizerUnavailable

    public var errorDescription: String? {
        switch self {
        case .permissionDenied: return "Speech recognition permission denied"
        case .languageNotSupported(let l): return "Language not supported: \(l)"
        case .audioSetupFailed: return "Audio engine setup failed"
        case .recognizerUnavailable: return "Speech recognizer is unavailable"
        }
    }
}
