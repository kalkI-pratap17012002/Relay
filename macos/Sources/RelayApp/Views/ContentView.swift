import SwiftUI
import RelayShared
import UniformTypeIdentifiers

enum AppTab: String, CaseIterable {
    case devices = "Devices"
    case transfers = "Transfers"
    case cast = "Cast"
    case subtitles = "Subtitles"
    case history = "History"
    case trustedDevices = "Trusted"
    case security = "Security"
}

struct ContentView: View {
    @ObservedObject var discoveryManager: DiscoveryManager
    @ObservedObject var trustStore: TrustStore
    @ObservedObject var transferManager: TransferManager
    @ObservedObject var screenCapture: ScreenCapture
    @ObservedObject var encodePipeline: EncodePipeline
    @ObservedObject var speechTranscriber: SpeechTranscriber

    @StateObject private var pairingHandshake = PairingHandshake()
    @State private var showPairingSheet = false
    @State private var selectedTab: AppTab = .devices
    @State private var pairingDevice: DiscoveredDevice?
    @State private var isDroppingFile = false

    var body: some View {
        NavigationSplitView {
            DeviceListView(discoveryManager: discoveryManager)
                .navigationSplitViewColumnWidth(min: 200, ideal: 250)
        } detail: {
            detailContent
        }
        .navigationTitle("Relay")
        .toolbar { toolbarItems }
        .sheet(isPresented: $showPairingSheet) {
            if let device = pairingDevice {
                PairingSheet(
                    handshake: pairingHandshake,
                    deviceName: device.name,
                    onAccept: { handlePairingAccept() },
                    onReject: { handlePairingReject() }
                )
            }
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $isDroppingFile) { providers in
            handleFileDrop(providers)
        }
        .overlay {
            if isDroppingFile {
                dropOverlay
            }
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch selectedTab {
        case .devices:
            if let selected = discoveryManager.selectedDevice {
                DeviceDetailView(
                    device: selected,
                    isTrusted: trustStore.isTrusted(deviceId: selected.id),
                    onPair: { startPairing(with: selected) },
                    onTransfer: { selectFileForTransfer(to: selected) }
                )
            } else {
                Text("Select a device")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
        case .transfers:
            TransferProgressView(transferManager: transferManager)
                .padding()
        case .cast:
            CapturePreviewView(screenCapture: screenCapture, encodePipeline: encodePipeline)
        case .subtitles:
            SubtitleSettingsView(transcriber: speechTranscriber)
        case .history:
            TransferHistoryView(transferManager: transferManager)
        case .trustedDevices:
            TrustedDevicesView(trustStore: trustStore)
        case .security:
            SecurityAuditView(trustStore: trustStore)
        }
    }

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            HStack(spacing: 12) {
                if discoveryManager.isScanning {
                    ProgressView()
                        .controlSize(.small)
                }
                Button {
                    discoveryManager.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Refresh device list")
            }
        }

        ToolbarItemGroup(placement: .automatic) {
            Picker("View", selection: $selectedTab) {
                ForEach(AppTab.allCases, id: \.self) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var dropOverlay: some View {
        RoundedRectangle(cornerRadius: 12)
            .strokeBorder(style: StrokeStyle(lineWidth: 3, dash: [8]))
            .foregroundStyle(.tint)
            .background(.tint.opacity(0.05))
            .overlay {
                VStack(spacing: 8) {
                    Image(systemName: "arrow.down.doc.fill")
                        .font(.system(size: 32))
                    Text("Drop files to transfer")
                        .font(.headline)
                }
                .foregroundStyle(.tint)
            }
            .padding(20)
    }

    // MARK: - Actions

    private func startPairing(with device: DiscoveredDevice) {
        pairingDevice = device
        pairingHandshake.initiatePairing(with: device)
        showPairingSheet = true
    }

    private func handlePairingAccept() {
        guard let result = pairingHandshake.acceptPairing() else { return }
        let trusted = TrustedDevice(
            id: result.remoteDeviceId,
            name: result.remoteDeviceName,
            platform: result.remotePlatform,
            publicKeyData: result.remotePublicKey,
            certificateData: result.remoteCertificate,
            pairedAt: Date()
        )
        trustStore.addTrustedDevice(trusted)

        Task {
            try? await Task.sleep(for: .seconds(1.5))
            showPairingSheet = false
            pairingHandshake.reset()
        }
    }

    private func handlePairingReject() {
        pairingHandshake.rejectPairing()
        Task {
            try? await Task.sleep(for: .seconds(1))
            showPairingSheet = false
            pairingHandshake.reset()
        }
    }

    private func selectFileForTransfer(to device: DiscoveredDevice) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Select a file to send to \(device.name)"

        panel.begin { response in
            if response == .OK, let url = panel.url {
                initiateTransfer(file: url, to: device)
            }
        }
    }

    private func initiateTransfer(file url: URL, to device: DiscoveredDevice) {
        do {
            let (_, _) = try transferManager.prepareSend(
                filePath: url,
                to: device.id,
                deviceName: device.name
            )
            selectedTab = .transfers
        } catch {
            print("Failed to prepare transfer: \(error)")
        }
    }

    private func handleFileDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let selected = discoveryManager.selectedDevice else { return false }

        for provider in providers {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                guard let data = data as? Data,
                      let url = URL(dataRepresentation: data, relativeTo: nil) else { return }

                Task { @MainActor in
                    initiateTransfer(file: url, to: selected)
                }
            }
        }
        return true
    }
}

struct DeviceDetailView: View {
    let device: DiscoveredDevice
    let isTrusted: Bool
    let onPair: () -> Void
    let onTransfer: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: platformIcon(device.platform))
                .font(.system(size: 48))
                .foregroundStyle(.tint)

            Text(device.name)
                .font(.title)

            HStack(spacing: 8) {
                Text(device.platform.rawValue.capitalized)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                if isTrusted {
                    Label("Paired", systemImage: "checkmark.shield.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }

            GroupBox("Details") {
                VStack(alignment: .leading, spacing: 8) {
                    LabeledContent("Host", value: device.host)
                    LabeledContent("Port", value: "\(device.port)")
                    LabeledContent("Protocol", value: device.protocolVersion)
                    LabeledContent("Capabilities", value: device.capabilities.descriptions.joined(separator: ", "))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
            }
            .frame(maxWidth: 350)

            HStack(spacing: 12) {
                if !isTrusted {
                    Button {
                        onPair()
                    } label: {
                        Label("Pair", systemImage: "lock.shield")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }

                Button {
                    onTransfer()
                } label: {
                    Label("Send File", systemImage: "arrow.up.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(!isTrusted)
            }
        }
        .padding()
    }
}

func platformIcon(_ platform: DevicePlatform) -> String {
    switch platform {
    case .macOS: return "desktopcomputer"
    case .iOS: return "iphone"
    case .android: return "candybarphone"
    case .web: return "globe"
    }
}
