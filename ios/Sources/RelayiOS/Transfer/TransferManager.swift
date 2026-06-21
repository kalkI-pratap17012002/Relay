import Foundation
import CryptoKit
import RelayShared

public final class TransferManager: @unchecked Sendable {
    public private(set) var activeTransfers: [TransferRecord] = []
    public private(set) var transferHistory: [TransferRecord] = []
    public var onTransfersChanged: (() -> Void)?

    private let resumeState: ResumeState
    private var chunkWriters: [String: ChunkWriter] = [:]
    private var chunkReaders: [String: ChunkReader] = [:]

    public let storageDirectory: URL

    public init(storageDirectory: URL? = nil) {
        self.storageDirectory = storageDirectory
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.resumeState = ResumeState()
    }

    // MARK: - Sending

    public func prepareSend(
        filePath: URL,
        to deviceId: String,
        deviceName: String
    ) throws -> (transferId: String, manifest: ChunkManifest) {
        let transferId = UUID().uuidString
        let reader = try ChunkReader(filePath: filePath)
        chunkReaders[transferId] = reader

        let manifest = reader.manifest(transferId: transferId)
        let record = TransferRecord(
            id: transferId,
            fileName: manifest.fileName,
            fileSize: manifest.fileSize,
            direction: .sending,
            peerDeviceId: deviceId,
            peerDeviceName: deviceName
        )
        activeTransfers.append(record)
        onTransfersChanged?()

        return (transferId, manifest)
    }

    public func readChunk(transferId: String, index: UInt32) throws -> Chunk {
        guard let reader = chunkReaders[transferId] else {
            throw TransferError.unknownTransfer(transferId)
        }
        let chunk = try reader.readChunk(at: index)

        updateTransferProgress(
            transferId: transferId,
            bytesTransferred: UInt64(index + 1) * UInt64(reader.chunkSize),
            totalChunks: reader.totalChunks,
            completedChunks: index + 1
        )

        return chunk
    }

    public func completeSend(transferId: String) {
        chunkReaders.removeValue(forKey: transferId)
        finalizeTransfer(transferId: transferId, status: .completed)
    }

    // MARK: - Receiving

    public func prepareReceive(
        manifest: ChunkManifest,
        from deviceId: String,
        deviceName: String
    ) throws -> UInt32 {
        let writer = try ChunkWriter(manifest: manifest)

        if let existing = resumeState.load(transferId: manifest.transferId) {
            let confirmedSet = Set(0..<existing.lastConfirmedChunk)
            writer.setConfirmedChunks(confirmedSet)
        }

        chunkWriters[manifest.transferId] = writer

        let record = TransferRecord(
            id: manifest.transferId,
            fileName: manifest.fileName,
            fileSize: manifest.fileSize,
            direction: .receiving,
            peerDeviceId: deviceId,
            peerDeviceName: deviceName,
            bytesTransferred: UInt64(writer.lastConfirmedChunk) * UInt64(manifest.chunkSize)
        )
        activeTransfers.append(record)
        onTransfersChanged?()

        return writer.lastConfirmedChunk
    }

    public func receiveChunk(transferId: String, chunk: Chunk) throws {
        guard let writer = chunkWriters[transferId] else {
            throw TransferError.unknownTransfer(transferId)
        }

        try writer.writeChunk(chunk)

        updateTransferProgress(
            transferId: transferId,
            bytesTransferred: UInt64(writer.confirmedChunks.count) * UInt64(writer.manifest.chunkSize),
            totalChunks: writer.manifest.totalChunks,
            completedChunks: UInt32(writer.confirmedChunks.count)
        )

        if writer.confirmedChunks.count % 10 == 0 {
            saveResumeState(for: writer)
        }
    }

    public func receiveChunks(transferId: String, chunks: [Chunk]) throws {
        for chunk in chunks {
            try receiveChunk(transferId: transferId, chunk: chunk)
        }
    }

    public func completeReceive(transferId: String) throws -> URL {
        guard let writer = chunkWriters[transferId] else {
            throw TransferError.unknownTransfer(transferId)
        }

        let destination = try writer.assemble(to: storageDirectory)
        chunkWriters.removeValue(forKey: transferId)
        resumeState.remove(transferId: transferId)
        finalizeTransfer(transferId: transferId, status: .completed)

        return destination
    }

    // MARK: - Resume

    public func getResumeOffset(transferId: String) -> UInt32 {
        if let writer = chunkWriters[transferId] {
            return writer.lastConfirmedChunk
        }
        if let entry = resumeState.load(transferId: transferId) {
            return entry.lastConfirmedChunk
        }
        return 0
    }

    // MARK: - Cancel

    public func cancelTransfer(transferId: String) {
        chunkReaders.removeValue(forKey: transferId)
        if let writer = chunkWriters.removeValue(forKey: transferId) {
            saveResumeState(for: writer)
        }
        finalizeTransfer(transferId: transferId, status: .cancelled)
    }

    // MARK: - History

    public func clearHistory() {
        transferHistory.removeAll()
        onTransfersChanged?()
    }

    public var hasActiveTransfers: Bool {
        !activeTransfers.isEmpty
    }

    // MARK: - Private

    private func updateTransferProgress(
        transferId: String,
        bytesTransferred: UInt64,
        totalChunks: UInt32,
        completedChunks: UInt32
    ) {
        guard let idx = activeTransfers.firstIndex(where: { $0.id == transferId }) else { return }
        activeTransfers[idx].bytesTransferred = bytesTransferred
        activeTransfers[idx].status = .inProgress(
            progress: Double(completedChunks) / Double(totalChunks)
        )
        onTransfersChanged?()
    }

    private func finalizeTransfer(transferId: String, status: TransferStatus) {
        if let idx = activeTransfers.firstIndex(where: { $0.id == transferId }) {
            var record = activeTransfers.remove(at: idx)
            record.status = status
            record.completedAt = Date()
            transferHistory.insert(record, at: 0)
            onTransfersChanged?()
        }
    }

    private func saveResumeState(for writer: ChunkWriter) {
        let entry = ResumeStateEntry(
            transferId: writer.transferId,
            fileName: writer.manifest.fileName,
            fileSize: writer.manifest.fileSize,
            fileHashHex: writer.manifest.fileHash.map { String(format: "%02x", $0) }.joined(),
            chunkSize: writer.manifest.chunkSize,
            totalChunks: writer.manifest.totalChunks,
            lastConfirmedChunk: writer.lastConfirmedChunk,
            tempDirectoryPath: writer.tempDirectory.path
        )
        resumeState.save(entry)
    }
}

public enum TransferError: Error, LocalizedError {
    case unknownTransfer(String)
    case peerNotTrusted
    case rejected

    public var errorDescription: String? {
        switch self {
        case .unknownTransfer(let id): return "Unknown transfer: \(id)"
        case .peerNotTrusted: return "Peer device is not trusted"
        case .rejected: return "Transfer was rejected"
        }
    }
}
