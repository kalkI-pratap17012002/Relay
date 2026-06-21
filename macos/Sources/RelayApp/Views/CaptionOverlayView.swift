import SwiftUI

struct CaptionOverlayView: View {
    let cues: [SubtitleCue]

    var body: some View {
        VStack(spacing: 4) {
            ForEach(cues.suffix(2)) { cue in
                Text(cue.text)
                    .font(.title3)
                    .fontWeight(.medium)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 6))
                    .shadow(radius: 2)
            }
        }
        .padding(.bottom, 40)
        .padding(.horizontal, 20)
        .animation(.easeInOut(duration: 0.2), value: cues.map(\.id))
    }
}

struct SubtitleSettingsView: View {
    @AppStorage("subtitleFontSize") private var fontSize: Double = 18
    @AppStorage("subtitlePosition") private var position: String = "bottom"
    @AppStorage("subtitleBackgroundOpacity") private var backgroundOpacity: Double = 0.7
    @AppStorage("subtitleLanguage") private var language: String = "en-US"

    @ObservedObject var transcriber: SpeechTranscriber

    var body: some View {
        Form {
            Section("Appearance") {
                HStack {
                    Text("Font Size")
                    Slider(value: $fontSize, in: 12...36, step: 2) {
                        Text("Font Size")
                    }
                    Text("\(Int(fontSize))pt")
                        .monospacedDigit()
                        .frame(width: 40)
                }

                Picker("Position", selection: $position) {
                    Text("Bottom").tag("bottom")
                    Text("Top").tag("top")
                }

                HStack {
                    Text("Background")
                    Slider(value: $backgroundOpacity, in: 0...1, step: 0.1) {
                        Text("Background Opacity")
                    }
                    Text("\(Int(backgroundOpacity * 100))%")
                        .monospacedDigit()
                        .frame(width: 40)
                }
            }

            Section("Speech Recognition") {
                Picker("Language", selection: $language) {
                    ForEach(transcriber.availableLanguages, id: \.self) { lang in
                        Text(Locale.current.localizedString(forIdentifier: lang) ?? lang)
                            .tag(lang)
                    }
                }
                .onChange(of: language) { newValue in
                    transcriber.changeLanguage(newValue)
                }

                HStack {
                    Text("Status")
                    Spacer()
                    statusBadge
                }

                if !transcriber.isAuthorized {
                    Button("Request Permission") {
                        Task { await transcriber.requestAuthorization() }
                    }
                    .buttonStyle(.borderedProminent)
                }

                if transcriber.state == .transcribing {
                    Text(transcriber.currentTranscription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Section("File Subtitles") {
                Button("Load SRT/VTT File...") {
                    loadSubtitleFile()
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Subtitle Settings")
    }

    private var statusBadge: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)
            Text(transcriber.state.rawValue.capitalized)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var statusColor: Color {
        switch transcriber.state {
        case .transcribing: return .green
        case .ready, .paused: return .yellow
        case .idle, .requestingPermission: return .gray
        case .failed, .unavailable: return .red
        }
    }

    private func loadSubtitleFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.init(filenameExtension: "srt")!, .init(filenameExtension: "vtt")!]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.message = "Select a subtitle file (SRT or VTT)"

        panel.begin { response in
            if response == .OK, let url = panel.url {
                let loader = SubtitleFileLoader()
                if let cues = try? loader.load(from: url) {
                    print("Loaded \(cues.count) subtitle cues from \(url.lastPathComponent)")
                }
            }
        }
    }
}
