import SwiftUI

struct TransferProgressView: View {
    @ObservedObject var transferManager: TransferManager

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if transferManager.activeTransfers.isEmpty {
                Text("No active transfers")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding()
            } else {
                ForEach(transferManager.activeTransfers) { transfer in
                    TransferItemView(transfer: transfer) {
                        transferManager.cancelTransfer(transferId: transfer.id)
                    }
                }
            }
        }
    }
}

struct TransferItemView: View {
    let transfer: TransferRecord
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: transfer.direction == .sending ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                    .foregroundStyle(transfer.direction == .sending ? .blue : .green)

                VStack(alignment: .leading, spacing: 2) {
                    Text(transfer.fileName)
                        .font(.body)
                        .lineLimit(1)

                    Text("\(transfer.direction == .sending ? "To" : "From") \(transfer.peerDeviceName) — \(transfer.fileSizeFormatted)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if transfer.status.isActive {
                    Button {
                        onCancel()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            if case .inProgress(let progress) = transfer.status {
                ProgressView(value: progress)
                    .progressViewStyle(.linear)

                HStack {
                    Text(transfer.speedFormatted)
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    Spacer()

                    Text("ETA: \(transfer.etaFormatted)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            statusBadge
        }
        .padding(12)
        .background(.quaternary.opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch transfer.status {
        case .completed:
            Label("Completed", systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
        case .failed(let msg):
            Label(msg, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.red)
        case .cancelled:
            Label("Cancelled", systemImage: "xmark.circle")
                .font(.caption)
                .foregroundStyle(.orange)
        case .paused:
            Label("Paused — will resume on reconnect", systemImage: "pause.circle")
                .font(.caption)
                .foregroundStyle(.yellow)
        default:
            EmptyView()
        }
    }
}
