import CryptoKit
import Foundation

/// Identifies a song for the cache (and later for the LRCLIB lookup).
nonisolated struct LyricsQuery: Hashable, Sendable {
    var title: String
    var artist: String
    var duration: Double

    init(title: String, artist: String, duration: Double) {
        self.title = title
        self.artist = artist
        self.duration = duration
    }

    init(_ track: TrackInfo) {
        self.init(title: track.title, artist: track.artist, duration: track.duration)
    }

    /// One song, whatever the capitalisation or sub-second duration.
    var storageKey: String {
        "\(title)|\(artist)|\(Int(duration.rounded()))".lowercased()
    }
}

/// What the app shows for a track. Stores the raw LRC so the cache stays simple.
nonisolated enum LyricsResult: Codable, Equatable, Sendable {
    case synced(lrc: String)
    /// Lyrics of a version whose length differs (seconds, positive = LRCLIB's is longer).
    case syncedOtherVersion(lrc: String, durationDifference: Double)
    case plain(String)
    case instrumental
    case notFound
}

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
