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
