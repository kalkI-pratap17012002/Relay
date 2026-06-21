import SwiftUI

struct TransferHistoryView: View {
    @ObservedObject var transferManager: TransferManager

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Transfer History")
                    .font(.headline)

                Spacer()

                if !transferManager.transferHistory.isEmpty {
                    Button("Clear") {
                        transferManager.clearHistory()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)

            Divider()

            if transferManager.transferHistory.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)

                    Text("No transfer history")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(transferManager.transferHistory) { record in
                    HistoryRow(record: record)
                }
                .listStyle(.plain)
            }
        }
    }
}

struct HistoryRow: View {
    let record: TransferRecord

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: record.direction == .sending ? "arrow.up.circle" : "arrow.down.circle")
                .foregroundStyle(statusColor)

            VStack(alignment: .leading, spacing: 2) {
                Text(record.fileName)
                    .font(.body)
                    .lineLimit(1)

                HStack(spacing: 4) {
                    Text(record.direction == .sending ? "Sent to" : "Received from")
                    Text(record.peerDeviceName)
                        .fontWeight(.medium)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text(record.fileSizeFormatted)
                    .font(.caption)

                if let completed = record.completedAt {
                    Text(timeAgo(completed))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var statusColor: Color {
        switch record.status {
        case .completed: return .green
        case .failed: return .red
        case .cancelled: return .orange
        default: return .secondary
        }
    }

    private func timeAgo(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
