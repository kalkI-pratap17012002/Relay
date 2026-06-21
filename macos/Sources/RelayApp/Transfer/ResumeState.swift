import Foundation

struct ResumeStateEntry: Codable {
    let transferId: String
    let fileName: String
    let fileSize: UInt64
    let fileHashHex: String
    let chunkSize: UInt32
    let totalChunks: UInt32
    let lastConfirmedChunk: UInt32
    let tempDirectoryPath: String
    let timestamp: Date
}

final class ResumeState {
    private let storageKey = "com.relay.resumestate"

    func save(_ entry: ResumeStateEntry) {
        var entries = loadAll()
        entries.removeAll { $0.transferId == entry.transferId }
        entries.append(entry)
        persist(entries)
    }

    func load(transferId: String) -> ResumeStateEntry? {
        loadAll().first { $0.transferId == transferId }
    }

    func remove(transferId: String) {
        var entries = loadAll()
        entries.removeAll { $0.transferId == transferId }
        persist(entries)
    }

    func loadAll() -> [ResumeStateEntry] {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return [] }
        return (try? JSONDecoder().decode([ResumeStateEntry].self, from: data)) ?? []
    }

    func removeStale(olderThan interval: TimeInterval = 7 * 24 * 3600) {
        let cutoff = Date().addingTimeInterval(-interval)
        var entries = loadAll()
        entries.removeAll { $0.timestamp < cutoff }
        persist(entries)
    }

    private func persist(_ entries: [ResumeStateEntry]) {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}
