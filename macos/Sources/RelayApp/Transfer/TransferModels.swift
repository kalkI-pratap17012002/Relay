import Foundation

enum TransferDirection: String, Codable, Sendable {
    case sending
    case receiving
}

enum TransferStatus: Equatable, Sendable {
    case pending
    case inProgress(progress: Double)
    case paused(completedChunks: UInt32)
    case completed
    case failed(String)
    case cancelled

    var isActive: Bool {
        switch self {
        case .pending, .inProgress: return true
        default: return false
        }
    }
}

struct TransferRecord: Identifiable, Sendable {
    let id: String
    let fileName: String
    let fileSize: UInt64
    let direction: TransferDirection
    let peerDeviceId: String
    let peerDeviceName: String
    let startedAt: Date
    var completedAt: Date?
    var status: TransferStatus
    var bytesTransferred: UInt64

    var progress: Double {
        guard fileSize > 0 else { return 0 }
        return Double(bytesTransferred) / Double(fileSize)
    }

    var speedBytesPerSecond: Double {
        let elapsed = (completedAt ?? Date()).timeIntervalSince(startedAt)
        guard elapsed > 0 else { return 0 }
        return Double(bytesTransferred) / elapsed
    }

    var speedFormatted: String {
        let speed = speedBytesPerSecond
        if speed > 1_000_000_000 {
            return String(format: "%.1f GB/s", speed / 1_000_000_000)
        } else if speed > 1_000_000 {
            return String(format: "%.1f MB/s", speed / 1_000_000)
        } else if speed > 1_000 {
            return String(format: "%.1f KB/s", speed / 1_000)
        }
        return String(format: "%.0f B/s", speed)
    }

    var etaFormatted: String {
        let speed = speedBytesPerSecond
        guard speed > 0 else { return "--" }
        let remaining = Double(fileSize - bytesTransferred) / speed
        if remaining < 60 { return "\(Int(remaining))s" }
        if remaining < 3600 { return "\(Int(remaining / 60))m \(Int(remaining.truncatingRemainder(dividingBy: 60)))s" }
        return "\(Int(remaining / 3600))h \(Int((remaining.truncatingRemainder(dividingBy: 3600)) / 60))m"
    }

    var fileSizeFormatted: String {
        ByteCountFormatter.string(fromByteCount: Int64(fileSize), countStyle: .file)
    }
}
