import SwiftUI
import RelayShared

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsTab()
                .tabItem {
                    Label("General", systemImage: "gear")
                }

            NetworkSettingsTab()
                .tabItem {
                    Label("Network", systemImage: "network")
                }

            CaptureSettingsTab()
                .tabItem {
                    Label("Capture", systemImage: "rectangle.dashed.badge.record")
                }

            AboutTab()
                .tabItem {
                    Label("About", systemImage: "info.circle")
                }
        }
        .frame(width: 480, height: 360)
    }
}

struct GeneralSettingsTab: View {
    @AppStorage("launchAtLogin") private var launchAtLogin = false
    @AppStorage("showMenuBarExtra") private var showMenuBarExtra = true
    @AppStorage("showNotifications") private var showNotifications = true
    @AppStorage("autoAcceptFromTrusted") private var autoAcceptFromTrusted = false
    @AppStorage("downloadDirectory") private var downloadDirectory = "~/Downloads"

    var body: some View {
        Form {
            Section("Startup") {
                Toggle("Launch at login", isOn: $launchAtLogin)
                Toggle("Show in menu bar", isOn: $showMenuBarExtra)
            }

            Section("Transfers") {
                Toggle("Show notifications", isOn: $showNotifications)
                Toggle("Auto-accept from trusted devices", isOn: $autoAcceptFromTrusted)
                HStack {
                    Text("Download to:")
                    Text(downloadDirectory)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Button("Change...") {
                        chooseDownloadDirectory()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private func chooseDownloadDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Choose a download directory for received files"

        if panel.runModal() == .OK, let url = panel.url {
            downloadDirectory = url.path
        }
    }
}

struct NetworkSettingsTab: View {
    @AppStorage("servicePort") private var servicePort = 0
    @AppStorage("deviceDisplayName") private var deviceDisplayName = ""
    @AppStorage("advertisingEnabled") private var advertisingEnabled = true

    var body: some View {
        Form {
            Section("Discovery") {
                Toggle("Advertise this device", isOn: $advertisingEnabled)
                HStack {
                    Text("Device name:")
                    TextField("Auto", text: $deviceDisplayName)
                        .textFieldStyle(.roundedBorder)
                }
                HStack {
                    Text("Service port:")
                    TextField("Auto", value: $servicePort, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 80)
                    Text("(0 = auto)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Security") {
                Text("All connections use mutual TLS with pinned certificates.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Paired devices are stored in the macOS Keychain.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding()
    }
}

struct CaptureSettingsTab: View {
    @AppStorage("captureFrameRate") private var captureFrameRate = 30
    @AppStorage("captureResolution") private var captureResolution = "1080p"
    @AppStorage("encoderBitRate") private var encoderBitRate = 4_000_000
    @AppStorage("showCursor") private var showCursor = true
    @AppStorage("hardwareEncoding") private var hardwareEncoding = true

    var body: some View {
        Form {
            Section("Screen Capture") {
                Picker("Frame rate:", selection: $captureFrameRate) {
                    Text("30 fps").tag(30)
                    Text("60 fps").tag(60)
                }
                Picker("Resolution:", selection: $captureResolution) {
                    Text("720p (1280x720)").tag("720p")
                    Text("1080p (1920x1080)").tag("1080p")
                }
                Toggle("Show cursor", isOn: $showCursor)
            }

            Section("Encoding") {
                HStack {
                    Text("Bit rate:")
                    Slider(value: Binding(
                        get: { Double(encoderBitRate) },
                        set: { encoderBitRate = Int($0) }
                    ), in: 1_000_000...10_000_000, step: 500_000)
                    Text(formatBitRate(Int32(encoderBitRate)))
                        .frame(width: 70, alignment: .trailing)
                        .monospacedDigit()
                }
                Toggle("Prefer hardware encoding", isOn: $hardwareEncoding)
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private func formatBitRate(_ rate: Int32) -> String {
        if rate >= 1_000_000 {
            return String(format: "%.1f Mbps", Double(rate) / 1_000_000)
        }
        return String(format: "%d kbps", rate / 1000)
    }
}

struct AboutTab: View {
    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(.system(size: 48))
                .foregroundStyle(.tint)

            Text("Relay")
                .font(.title)
                .fontWeight(.bold)

            Text("Version 1.0.0")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Text("Zero-cloud, local-network file transfer and screen casting")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)

            GroupBox {
                VStack(alignment: .leading, spacing: 6) {
                    LabeledContent("Protocol Version", value: RelayConstants.protocolVersion)
                    LabeledContent("Service Type", value: RelayConstants.serviceType)
                    LabeledContent("Chunk Size", value: ByteCountFormatter.string(fromByteCount: Int64(RelayConstants.chunkSize), countStyle: .file))
                    LabeledContent("Platform", value: "macOS")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
            }
            .frame(maxWidth: 300)

            Spacer()

            Text("Built by Ayush Kumar")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding()
    }
}
