import SwiftUI
import RelayShared

struct CastControlView: View {
    @ObservedObject var castSender: CastSender
    @ObservedObject var castReceiver: CastReceiver
    @ObservedObject var discoveryManager: DiscoveryManager
    @ObservedObject var trustStore: TrustStore

    @State private var selectedDeviceForCast: DiscoveredDevice?
    @State private var showBitRateSlider = false
    @State private var bitRate: Double = 4_000_000

    var body: some View {
        VStack(spacing: 16) {
            Text("Screen Cast")
                .font(.headline)

            switch castSender.state {
            case .idle, .stopped, .failed:
                castSetupView
            case .requesting, .waitingForAccept:
                waitingView
            case .connecting:
                connectingView
            case .casting:
                castingView
            case .stopping:
                ProgressView("Stopping...")
            }

            Divider()

            receiverStatusView
        }
        .padding()
    }

    private var castSetupView: some View {
        VStack(spacing: 12) {
            Image(systemName: "tv.and.mediabox")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)

            Text("Select a device to cast your screen")
                .foregroundStyle(.secondary)

            let pairedDevices = discoveryManager.devices.filter {
                trustStore.isTrusted(deviceId: $0.id) && $0.capabilities.contains(.castReceive)
            }

            if pairedDevices.isEmpty {
                Text("No paired devices with cast capability found")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Picker("Target Device", selection: $selectedDeviceForCast) {
                    Text("Select...").tag(nil as DiscoveredDevice?)
                    ForEach(pairedDevices, id: \.id) { device in
                        Text(device.name).tag(device as DiscoveredDevice?)
                    }
                }
                .frame(maxWidth: 300)
            }

            Button("Start Casting") {
                guard let device = selectedDeviceForCast else { return }
                Task {
                    try? await castSender.startCast(to: device.id, deviceName: device.name)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(selectedDeviceForCast == nil)

            if castSender.state == .failed {
                Text("Cast failed. Please try again.")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private var waitingView: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("Waiting for \(castSender.targetDeviceName) to accept...")
                .foregroundStyle(.secondary)

            Button("Cancel") {
                castSender.stopCast()
            }
            .buttonStyle(.bordered)
        }
    }

    private var connectingView: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("Connecting to \(castSender.targetDeviceName)...")
                .foregroundStyle(.secondary)
        }
    }

    private var castingView: some View {
        VStack(spacing: 12) {
            HStack {
                Circle()
                    .fill(.red)
                    .frame(width: 10, height: 10)
                Text("Casting to \(castSender.targetDeviceName)")
                    .font(.headline)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    LabeledContent("Duration", value: formatDuration(castSender.castDuration))
                    LabeledContent("Frames Sent", value: "\(castSender.framesSent)")
                    LabeledContent("Bit Rate", value: formatBitRate(castSender.currentBitRate))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
            }

            if showBitRateSlider {
                VStack {
                    Slider(value: $bitRate, in: 500_000...10_000_000, step: 500_000) {
                        Text("Bit Rate")
                    }
                    Text(formatBitRate(Int32(bitRate)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .onChange(of: bitRate) { newValue in
                    castSender.updateBitRate(Int32(newValue))
                }
            }

            HStack(spacing: 12) {
                Button(showBitRateSlider ? "Hide Settings" : "Adjust Quality") {
                    showBitRateSlider.toggle()
                }
                .buttonStyle(.bordered)

                Button("Stop Cast") {
                    castSender.stopCast()
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }
        }
    }

    private var receiverStatusView: some View {
        VStack(spacing: 8) {
            Text("Incoming Casts")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            switch castReceiver.state {
            case .idle:
                Text("Ready to receive")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .incomingRequest:
                if let info = castReceiver.sessionInfo {
                    VStack(spacing: 8) {
                        Text("\(info.senderDeviceName) wants to cast")
                        HStack {
                            Button("Accept") {
                                // PeerConnection would be created here
                            }
                            .buttonStyle(.borderedProminent)

                            Button("Reject") {
                                castReceiver.rejectCast()
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            case .receiving:
                HStack {
                    Circle()
                        .fill(.green)
                        .frame(width: 8, height: 8)
                    Text("Receiving cast — \(castReceiver.framesReceived) frames")
                        .font(.caption)
                }
            case .connecting:
                ProgressView("Connecting...")
                    .font(.caption)
            case .stopped:
                Text("Cast ended")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .failed:
                Text("Cast failed")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private func formatDuration(_ duration: TimeInterval) -> String {
        let hours = Int(duration) / 3600
        let minutes = (Int(duration) % 3600) / 60
        let seconds = Int(duration) % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    private func formatBitRate(_ bitRate: Int32) -> String {
        if bitRate >= 1_000_000 {
            return String(format: "%.1f Mbps", Double(bitRate) / 1_000_000.0)
        } else {
            return String(format: "%d kbps", bitRate / 1000)
        }
    }
}
