import SwiftUI
import RelayShared

struct RelayMenuBarExtra: View {
    @ObservedObject var discoveryManager: DiscoveryManager
    @ObservedObject var transferManager: TransferManager
    @ObservedObject var screenCapture: ScreenCapture
    @ObservedObject var encodePipeline: EncodePipeline

    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection
            Divider()
            devicesSection
            Divider()
            castSection
            Divider()
            recentTransfersSection
            Divider()
            footerSection
        }
        .frame(width: 280)
    }

    private var headerSection: some View {
        HStack {
            Image(systemName: "antenna.radiowaves.left.and.right")
                .foregroundStyle(.tint)
            Text("Relay")
                .font(.headline)
            Spacer()
            statusBadge
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var statusBadge: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(discoveryManager.isScanning ? .green : .secondary)
                .frame(width: 6, height: 6)
            Text(discoveryManager.isScanning ? "Online" : "Offline")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var devicesSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Devices (\(discoveryManager.devices.count))")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.top, 6)

            if discoveryManager.devices.isEmpty {
                Text("No devices found")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 4)
            } else {
                ForEach(discoveryManager.devices, id: \.id) { device in
                    MenuBarDeviceRow(device: device)
                }
            }
        }
        .padding(.bottom, 4)
    }

    private var castSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            if encodePipeline.isRunning {
                HStack {
                    Circle()
                        .fill(.red)
                        .frame(width: 6, height: 6)
                    Text("Casting")
                        .font(.caption)
                    Spacer()
                    Text(String(format: "%.0f fps", encodePipeline.frameRate))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)

                Button("Stop Casting") {
                    encodePipeline.stop()
                    screenCapture.stopCapture()
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
            } else {
                Text("Not casting")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
            }
        }
    }

    private var recentTransfersSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Recent Transfers")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.top, 6)

            let active = transferManager.activeTransfers
            let recent = transferManager.transferHistory.prefix(3)

            if active.isEmpty && recent.isEmpty {
                Text("No transfers")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 4)
            } else {
                ForEach(active) { transfer in
                    MenuBarTransferRow(transfer: transfer, isActive: true)
                }
                ForEach(Array(recent)) { transfer in
                    MenuBarTransferRow(transfer: transfer, isActive: false)
                }
            }
        }
        .padding(.bottom, 4)
    }

    private var footerSection: some View {
        HStack {
            Button("Open Relay") {
                NSApplication.shared.activate(ignoringOtherApps: true)
            }
            Spacer()
            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

private struct MenuBarDeviceRow: View {
    let device: DiscoveredDevice

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: platformIcon(device.platform))
                .frame(width: 16)
                .foregroundStyle(.secondary)
            Text(device.name)
                .font(.caption)
                .lineLimit(1)
            Spacer()
            Text(device.platform.rawValue)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 2)
    }
}

private struct MenuBarTransferRow: View {
    let transfer: TransferRecord
    let isActive: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: transfer.direction == .sending ? "arrow.up.doc" : "arrow.down.doc")
                .frame(width: 16)
                .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(transfer.fileName)
                    .font(.caption)
                    .lineLimit(1)
                Text(transfer.fileSizeFormatted)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            if isActive {
                Text("\(Int(transfer.progress * 100))%")
                    .font(.caption2)
                    .monospacedDigit()
            } else {
                Image(systemName: statusIcon(transfer.status))
                    .font(.caption2)
                    .foregroundStyle(statusColor(transfer.status))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 2)
    }

    private func statusIcon(_ status: TransferStatus) -> String {
        switch status {
        case .completed: return "checkmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        case .cancelled: return "minus.circle.fill"
        default: return "circle"
        }
    }

    private func statusColor(_ status: TransferStatus) -> Color {
        switch status {
        case .completed: return .green
        case .failed: return .red
        case .cancelled: return .orange
        default: return .secondary
        }
    }
}
