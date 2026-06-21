import Foundation
import CryptoKit

public struct ChunkManifest: Sendable {
    public let transferId: String
    public let fileName: String
    public let fileSize: UInt64
    public let fileHash: Data
    public let chunkSize: UInt32
    public let totalChunks: UInt32

    public init(transferId: String, fileName: String, fileSize: UInt64, fileHash: Data, chunkSize: UInt32, totalChunks: UInt32) {
        self.transferId = transferId
        self.fileName = fileName
        self.fileSize = fileSize
        self.fileHash = fileHash
        self.chunkSize = chunkSize
        self.totalChunks = totalChunks
    }
}

public struct Chunk: Sendable {
    public let index: UInt32
    public let data: Data
    public let hash: Data

    public init(index: UInt32, data: Data, hash: Data) {
        self.index = index
        self.data = data
        self.hash = hash
    }
}

public enum ChunkError: Error, LocalizedError {
    case fileNotFound(String)
    case readError(String)
    case hashMismatch(chunkIndex: UInt32)
    case fileHashMismatch
    case writeError(String)
    case invalidChunkIndex(UInt32)
    case assemblyFailed(String)

    public var errorDescription: String? {
        switch self {
        case .fileNotFound(let path): return "File not found: \(path)"
        case .readError(let msg): return "Read error: \(msg)"
        case .hashMismatch(let idx): return "Hash mismatch at chunk \(idx)"
        case .fileHashMismatch: return "Final file hash mismatch"
        case .writeError(let msg): return "Write error: \(msg)"
        case .invalidChunkIndex(let idx): return "Invalid chunk index: \(idx)"
        case .assemblyFailed(let msg): return "Assembly failed: \(msg)"
        }
    }
}

public final class ChunkReader {
    public let filePath: URL
    public let chunkSize: UInt32
    public let fileSize: UInt64
    public let totalChunks: UInt32
    public let fileHash: Data

    public init(filePath: URL, chunkSize: UInt32 = 1_048_576) throws {
        self.filePath = filePath
        self.chunkSize = chunkSize

        let attrs = try FileManager.default.attributesOfItem(atPath: filePath.path)
        guard let size = attrs[.size] as? UInt64 else {
            throw ChunkError.fileNotFound(filePath.path)
        }
        self.fileSize = size
        self.totalChunks = UInt32((size + UInt64(chunkSize) - 1) / UInt64(chunkSize))

        let handle = try FileHandle(forReadingFrom: filePath)
        defer { try? handle.close() }
        var hasher = SHA256()
        let bufferSize = 1_048_576
        while true {
            guard let chunk = try handle.read(upToCount: bufferSize), !chunk.isEmpty else { break }
            hasher.update(data: chunk)
        }
        self.fileHash = Data(hasher.finalize())
    }

    public func manifest(transferId: String) -> ChunkManifest {
        ChunkManifest(
            transferId: transferId,
            fileName: filePath.lastPathComponent,
            fileSize: fileSize,
            fileHash: fileHash,
            chunkSize: chunkSize,
            totalChunks: totalChunks
        )
    }

    public func readChunk(at index: UInt32) throws -> Chunk {
        guard index < totalChunks else {
            throw ChunkError.invalidChunkIndex(index)
        }

        let handle = try FileHandle(forReadingFrom: filePath)
        defer { try? handle.close() }

        let offset = UInt64(index) * UInt64(chunkSize)
        handle.seek(toFileOffset: offset)

        let remainingBytes = fileSize - offset
        let readSize = min(UInt64(chunkSize), remainingBytes)
        guard let data = try handle.read(upToCount: Int(readSize)) else {
            throw ChunkError.readError("Failed to read chunk \(index)")
        }

        let hash = Data(SHA256.hash(data: data))
        return Chunk(index: index, data: data, hash: hash)
    }

    public func readChunks(from startIndex: UInt32, count: Int) throws -> [Chunk] {
        let endIndex = min(startIndex + UInt32(count), totalChunks)
        var chunks: [Chunk] = []
        chunks.reserveCapacity(Int(endIndex - startIndex))
        for i in startIndex..<endIndex {
            chunks.append(try readChunk(at: i))
        }
        return chunks
    }
}

public final class ChunkWriter {
    public let transferId: String
    public let manifest: ChunkManifest
    public let tempDirectory: URL
    public private(set) var confirmedChunks: Set<UInt32> = []

    public init(manifest: ChunkManifest) throws {
        self.transferId = manifest.transferId
        self.manifest = manifest

        let tempBase = FileManager.default.temporaryDirectory
            .appendingPathComponent("relay_transfers", isDirectory: true)
        self.tempDirectory = tempBase.appendingPathComponent(manifest.transferId, isDirectory: true)

        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    public var lastConfirmedChunk: UInt32 {
        confirmedChunks.isEmpty ? 0 : confirmedChunks.max()! + 1
    }

    public var remainingChunks: UInt32 {
        UInt32(Int(manifest.totalChunks) - confirmedChunks.count)
    }

    public var nextExpectedChunk: UInt32 {
        var idx: UInt32 = 0
        while confirmedChunks.contains(idx) && idx < manifest.totalChunks { idx += 1 }
        return idx
    }

    public var isComplete: Bool {
        confirmedChunks.count == Int(manifest.totalChunks)
    }

    public var progress: Double {
        guard manifest.totalChunks > 0 else { return 0 }
        return Double(confirmedChunks.count) / Double(manifest.totalChunks)
    }

    public func writeChunk(_ chunk: Chunk) throws {
        let expectedHash = Data(SHA256.hash(data: chunk.data))
        guard expectedHash == chunk.hash else {
            throw ChunkError.hashMismatch(chunkIndex: chunk.index)
        }

        let chunkPath = tempDirectory.appendingPathComponent("chunk_\(chunk.index)")
        try chunk.data.write(to: chunkPath)
        confirmedChunks.insert(chunk.index)
    }

    public func assemble(to destinationDir: URL) throws -> URL {
        let destination = destinationDir.appendingPathComponent(manifest.fileName)

        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }

        FileManager.default.createFile(atPath: destination.path, contents: nil)
        let handle = try FileHandle(forWritingTo: destination)
        defer { try? handle.close() }

        var fullHasher = SHA256()

        for i in 0..<manifest.totalChunks {
            let chunkPath = tempDirectory.appendingPathComponent("chunk_\(i)")
            let data = try Data(contentsOf: chunkPath)
            fullHasher.update(data: data)
            handle.write(data)
        }

        let finalHash = Data(fullHasher.finalize())
        guard finalHash == manifest.fileHash else {
            try? FileManager.default.removeItem(at: destination)
            throw ChunkError.fileHashMismatch
        }

        try? FileManager.default.removeItem(at: tempDirectory)
        return destination
    }

    public func setConfirmedChunks(_ chunks: Set<UInt32>) {
        confirmedChunks = chunks
    }

    public func cleanup() {
        try? FileManager.default.removeItem(at: tempDirectory)
    }
}
