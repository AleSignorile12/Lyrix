import Foundation
import Testing
@testable import LyricsVisualizer

/// Which player the iPhone follows, and when its Live Activity goes away.
struct PlaybackRulesTests {
    private func follow(_ current: PlaybackRules.Player, pinned: Bool = false, apple: Bool = false, spotify: Bool = false,
                        appleStarted: Bool = false, spotifyStarted: Bool = false) -> PlaybackRules.Player {
        PlaybackRules.follow(current: current, pinned: pinned, applePlaying: apple, spotifyPlaying: spotify,
                             appleStarted: appleStarted, spotifyStarted: spotifyStarted)
    }

    @Test func aPausedAppleMusicSongGivesWayToSpotify() {
        #expect(follow(.appleMusic, spotify: true) == .spotify)
        #expect(follow(.spotify, apple: true) == .appleMusic)
    }

    @Test func thePlayerThatJustStartedWinsEvenOverAPick() {
        #expect(follow(.appleMusic, pinned: true, spotify: true, spotifyStarted: true) == .spotify)
        #expect(follow(.spotify, pinned: true, apple: true, appleStarted: true) == .appleMusic)
    }

    @Test func aPickStaysWhileNothingStarts() {
        #expect(follow(.appleMusic, pinned: true, spotify: true) == .appleMusic)
        #expect(follow(.spotify, pinned: true, apple: true) == .spotify)
    }

    @Test func nothingPlayingChangesNothing() {
        #expect(follow(.appleMusic) == .appleMusic)
        #expect(follow(.spotify) == .spotify)
    }

    @Test func aPausedActivityGoesAwayAfterAMinute() {
        let now = Date(timeIntervalSince1970: 1_000)
        #expect(!PlaybackRules.activityExpired(pausedSince: nil, now: now))
        #expect(!PlaybackRules.activityExpired(pausedSince: now.addingTimeInterval(-59), now: now))
        #expect(PlaybackRules.activityExpired(pausedSince: now.addingTimeInterval(-60), now: now))
    }

    @Test func theRestingCardNeverOutlivesTheSong() {
        let now = Date(timeIntervalSince1970: 1_000)
        #expect(PlaybackRules.restingUntil(isPlaying: true, position: 60, duration: 200, now: now) == now.addingTimeInterval(140))
        #expect(PlaybackRules.restingUntil(isPlaying: false, position: 60, duration: 200, now: now) == nil)
        #expect(PlaybackRules.restingUntil(isPlaying: true, position: 60, duration: 0, now: now) == nil)
    }

    @Test func sameScheduleNeedsNoReload() {
        let first = WidgetSnapshot.preview
        var later = first
        later.position = first.position + 5
        later.capturedAt = first.capturedAt.addingTimeInterval(5)
        #expect(later.showsTheSame(as: first))
        later.position += 1  // a seek
        #expect(!later.showsTheSame(as: first))
        later = first
        later.isPlaying = false
        #expect(!later.showsTheSame(as: first))
    }
}
