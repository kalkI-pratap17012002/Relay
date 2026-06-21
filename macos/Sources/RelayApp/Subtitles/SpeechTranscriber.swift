import Foundation
import Speech
import Combine

enum TranscriberState: String, Sendable {
    case idle
    case requestingPermission
    case ready
    case transcribing
    case paused
    case failed
    case unavailable
}

struct TranscriptionResult: Sendable {
    let text: String
    let isFinal: Bool
    let timestamp: TimeInterval
    let confidence: Float
}

@MainActor
final class SpeechTranscriber: ObservableObject {
    @Published private(set) var state: TranscriberState = .idle
    @Published private(set) var currentTranscription: String = ""
    @Published private(set) var isAuthorized = false
    @Published var selectedLanguage: String = "en-US"
    @Published private(set) var availableLanguages: [String] = []

    private var speechRecognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var transcriptionStartTime: Date?
    private let audioEngine = AVAudioEngine()

    var onTranscriptionResult: ((TranscriptionResult) -> Void)?

    init() {
        loadAvailableLanguages()
    }

    func requestAuthorization() async {
        state = .requestingPermission

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            SFSpeechRecognizer.requestAuthorization { [weak self] status in
                Task { @MainActor in
                    guard let self = self else {
                        continuation.resume()
                        return
                    }
                    switch status {
                    case .authorized:
                        self.isAuthorized = true
                        self.state = .ready
                        self.setupRecognizer()
                    case .denied, .restricted:
                        self.isAuthorized = false
                        self.state = .failed
                    case .notDetermined:
                        self.state = .idle
                    @unknown default:
                        self.state = .failed
                    }
                    continuation.resume()
                }
            }
        }
    }

    func startTranscription() throws {
        guard state == .ready || state == .paused else { return }
        guard let recognizer = speechRecognizer, recognizer.isAvailable else {
            state = .unavailable
            return
        }

        recognitionTask?.cancel()

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        self.recognitionRequest = request

        transcriptionStartTime = Date()

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor in
                guard let self = self else { return }
                if let result = result {
                    self.handleRecognitionResult(result)
                }
                if let error = error {
                    self.handleRecognitionError(error)
                }
            }
        }

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.recognitionRequest?.append(buffer)
        }

        audioEngine.prepare()
        try audioEngine.start()

        state = .transcribing
    }

    func stopTranscription() {
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
        state = .ready
    }

    func pauseTranscription() {
        guard state == .transcribing else { return }
        audioEngine.pause()
        state = .paused
    }

    func resumeTranscription() throws {
        guard state == .paused else { return }
        try audioEngine.start()
        state = .transcribing
    }

    func changeLanguage(_ locale: String) {
        let wasTranscribing = state == .transcribing
        if wasTranscribing {
            stopTranscription()
        }
        selectedLanguage = locale
        setupRecognizer()
        if wasTranscribing {
            try? startTranscription()
        }
    }

    // MARK: - Private

    private func setupRecognizer() {
        speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: selectedLanguage))
    }

    private func loadAvailableLanguages() {
        availableLanguages = SFSpeechRecognizer.supportedLocales()
            .map { $0.identifier }
            .sorted()
    }

    private func handleRecognitionResult(_ result: SFSpeechRecognitionResult) {
        let text = result.bestTranscription.formattedString
        currentTranscription = text

        let elapsed = transcriptionStartTime.map { Date().timeIntervalSince($0) } ?? 0
        let confidence = result.bestTranscription.segments.last?.confidence ?? 0

        let transcriptionResult = TranscriptionResult(
            text: text,
            isFinal: result.isFinal,
            timestamp: elapsed,
            confidence: confidence
        )

        onTranscriptionResult?(transcriptionResult)

        if result.isFinal {
            currentTranscription = ""
        }
    }

    private func handleRecognitionError(_ error: Error) {
        let nsError = error as NSError
        if nsError.domain == "kAFAssistantErrorDomain" && nsError.code == 1110 {
            // No speech detected — restart
            if state == .transcribing {
                stopTranscription()
                try? startTranscription()
            }
            return
        }
        state = .failed
    }
}
