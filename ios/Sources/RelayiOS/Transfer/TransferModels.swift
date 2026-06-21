import Foundation

public enum TransferDirection: String, Codable, Sendable {
    case sending
    case receiving
}

public enum TransferStatus: Equatable, Sendable {
    case pending
    case inProgress(progress: Double)
    case paused(completedChunks: UInt32)
    case completed
    case failed(String)
    case cancelled

    public var isActive: Bool {
        switch self {
        case .pending, .inProgress: return true
        default: return false
        }
    }

    public static func == (lhs: TransferStatus, rhs: TransferStatus) -> Bool {
        switch (lhs, rhs) {
        case (.pending, .pending), (.completed, .completed), (.cancelled, .cancelled):
            return true
        case (.inProgress(let a), .inProgress(let b)):
            return a == b
        case (.paused(let a), .paused(let b)):
            return a == b
        case (.failed(let a), .failed(let b)):
            return a == b
        default:
            return false
        }
    }
}

public struct TransferRecord: Identifiable, Sendable {
    public let id: String
    public let fileName: String
    public let fileSize: UInt64
    public let direction: TransferDirection
    public let peerDeviceId: String
    public let peerDeviceName: String
    public let startedAt: Date
    public var completedAt: Date?
    public var status: TransferStatus
    public var bytesTransferred: UInt64

    public init(
        id: String, fileName: String, fileSize: UInt64,
        direction: TransferDirection, peerDeviceId: String, peerDeviceName: String,
        startedAt: Date = Date(), status: TransferStatus = .pending, bytesTransferred: UInt64 = 0
    ) {
        self.id = id
        self.fileName = fileName
        self.fileSize = fileSize
        self.direction = direction
        self.peerDeviceId = peerDeviceId
        self.peerDeviceName = peerDeviceName
        self.startedAt = startedAt
        self.status = status
        self.bytesTransferred = bytesTransferred
    }

    public var progress: Double {
        guard fileSize > 0 else { return 0 }
        return Double(bytesTransferred) / Double(fileSize)
    }

    public var speedBytesPerSecond: Double {
        let elapsed = (completedAt ?? Date()).timeIntervalSince(startedAt)
        guard elapsed > 0 else { return 0 }
        return Double(bytesTransferred) / elapsed
    }

    public var speedFormatted: String {
        let speed = speedBytesPerSecond
        if speed > 1_000_000_000 { return String(format: "%.1f GB/s", speed / 1_000_000_000) }
        if speed > 1_000_000 { return String(format: "%.1f MB/s", speed / 1_000_000) }
        if speed > 1_000 { return String(format: "%.1f KB/s", speed / 1_000) }
        return String(format: "%.0f B/s", speed)
    }

    public var fileSizeFormatted: String {
        ByteCountFormatter.string(fromByteCount: Int64(fileSize), countStyle: .file)
    }
}
