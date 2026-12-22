import CryptoKit
import Foundation

/// Lyrics saved on this Mac only, in the app's sandbox container (Caches).
/// Works offline and saves LRCLIB requests.
nonisolated struct LyricsCache: Sendable {
    /// "Not found" is retried after a day: LRCLIB may add the song later (risk B1).
    static let notFoundLifetime: TimeInterval = 24 * 60 * 60

    private struct Entry: Codable {
        var result: LyricsResult
        var savedAt: Date
    }

    private let folder: URL

    init(folder: URL = URL.cachesDirectory.appending(path: "Lyrics", directoryHint: .isDirectory)) {
        self.folder = folder
    }

    func result(for query: LyricsQuery) -> LyricsResult? {
        guard let data = try? Data(contentsOf: file(for: query)),
              let entry = try? JSONDecoder().decode(Entry.self, from: data) else { return nil }
        if entry.result == .notFound, Date.now.timeIntervalSince(entry.savedAt) > Self.notFoundLifetime {
            return nil
        }
        return entry.result
    }

    func save(_ result: LyricsResult, for query: LyricsQuery) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(Entry(result: result, savedAt: .now)) {
            try? data.write(to: file(for: query), options: .atomic)
        }
    }

    /// One file per song: a hash of title, artist and whole seconds.
    private func file(for query: LyricsQuery) -> URL {
        // "v2": the matching rules changed on 10 Dec, so older entries are ignored.
        let key = "v2|\(query.storageKey)"
        let hash = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appending(path: "\(hash).json")
    }
}
