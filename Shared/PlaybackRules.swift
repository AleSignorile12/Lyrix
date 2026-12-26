import Foundation

/// The iPhone app's decisions, kept apart from the players so tests can check them.
nonisolated enum PlaybackRules {
    enum Player: String, Sendable { case appleMusic, spotify }

    /// Which player to follow. One that has just started always wins. Otherwise a playing one
    /// wins over a silent one, unless the silent one was picked by hand (`pinned`).
    static func follow(current: Player, pinned: Bool, applePlaying: Bool, spotifyPlaying: Bool,
                       appleStarted: Bool, spotifyStarted: Bool) -> Player {
        if spotifyStarted { return .spotify }
        if appleStarted { return .appleMusic }
        guard !pinned else { return current }
        switch current {
        case .appleMusic: return !applePlaying && spotifyPlaying ? .spotify : .appleMusic
        case .spotify: return !spotifyPlaying && applePlaying ? .appleMusic : .spotify
        }
    }

    /// How long a paused song keeps its Live Activity: long enough to answer somebody and press
    /// play again, short enough not to sit there with nothing playing.
    static let pausedActivityLife: TimeInterval = 60

    static func activityExpired(pausedSince: Date?, now: Date) -> Bool {
        guard let pausedSince else { return false }
        return now.timeIntervalSince(pausedSince) >= pausedActivityLife
    }

    /// When the card left on the Lock Screen goes away once the app is asleep and can't follow
    /// the player any more: when the song ends. Nil: straight away.
    static func restingUntil(isPlaying: Bool, position: Double, duration: Double, now: Date) -> Date? {
        guard isPlaying, duration - position > 5 else { return nil }
        return now.addingTimeInterval(duration - position)
    }
}

nonisolated extension WidgetSnapshot {
    /// Whether the widgets, already running on `other`, would show the same as with this one:
    /// then there's nothing to reload (iOS allows a widget a limited number of reloads).
    func showsTheSame(as other: WidgetSnapshot) -> Bool {
        var a = self, b = other
        a.position = 0; b.position = 0
        a.capturedAt = .distantPast; b.capturedAt = .distantPast
        guard a == b else { return false }
        return abs(songTime(at: capturedAt) - other.songTime(at: capturedAt)) < 0.4
    }
}
