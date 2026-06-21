import Foundation

public struct ResumeStateEntry: Codable, Sendable {
    public let transferId: String
    public let fileName: String
    public let fileSize: UInt64
    public let fileHashHex: String
    public let chunkSize: UInt32
    public let totalChunks: UInt32
    public let lastConfirmedChunk: UInt32
    public let tempDirectoryPath: String
    public let timestamp: Date

    public init(
        transferId: String, fileName: String, fileSize: UInt64, fileHashHex: String,
        chunkSize: UInt32, totalChunks: UInt32, lastConfirmedChunk: UInt32,
        tempDirectoryPath: String, timestamp: Date = Date()
    ) {
        self.transferId = transferId
        self.fileName = fileName
        self.fileSize = fileSize
        self.fileHashHex = fileHashHex
        self.chunkSize = chunkSize
        self.totalChunks = totalChunks
        self.lastConfirmedChunk = lastConfirmedChunk
        self.tempDirectoryPath = tempDirectoryPath
        self.timestamp = timestamp
    }
}

public final class ResumeState: Sendable {
    private let storageKey: String

    public init(storageKey: String = "com.relay.ios.resumestate") {
        self.storageKey = storageKey
    }

    public func save(_ entry: ResumeStateEntry) {
        var entries = loadAll()
        entries.removeAll { $0.transferId == entry.transferId }
        entries.append(entry)
        persist(entries)
    }

    public func load(transferId: String) -> ResumeStateEntry? {
        loadAll().first { $0.transferId == transferId }
    }

    public func remove(transferId: String) {
        var entries = loadAll()
        entries.removeAll { $0.transferId == transferId }
        persist(entries)
    }

    public func loadAll() -> [ResumeStateEntry] {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return [] }
        return (try? JSONDecoder().decode([ResumeStateEntry].self, from: data)) ?? []
    }

    public func removeStale(olderThan interval: TimeInterval = 7 * 24 * 3600) {
        let cutoff = Date().addingTimeInterval(-interval)
        var entries = loadAll()
        entries.removeAll { $0.timestamp < cutoff }
        persist(entries)
    }

    public func removeAll() {
        persist([])
    }

    private func persist(_ entries: [ResumeStateEntry]) {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}
