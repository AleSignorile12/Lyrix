import Testing
@testable import LyricsVisualizer

/// The clock rules from the spike, with a fake player (no Spotify needed).
struct PlaybackClockTests {
    let start = ContinuousClock.now

    func reading(_ state: PlaybackState, _ position: Double, at seconds: Double) -> PositionSample {
        PositionSample(state: state, position: position, trackID: "x",
                       sampledAt: start + .seconds(seconds), positionLatency: .zero, totalLatency: .zero)
    }

    @Test func interpolatesBetweenReadings() {
        var clock = PlaybackClock()
        _ = clock.sync(to: reading(.playing, 10, at: 0))
        #expect(abs(clock.position(at: start + .seconds(1.5)) - 11.5) < 0.0001)
    }

    @Test func freezesWhilePaused() {
        var clock = PlaybackClock()
        _ = clock.sync(to: reading(.paused, 42, at: 0))
        #expect(clock.position(at: start + .seconds(30)) == 42)
    }

    @Test func ignoresJitterBelowTheThreshold() {
        var clock = PlaybackClock()
        _ = clock.sync(to: reading(.playing, 10, at: 0))
        _ = clock.sync(to: reading(.playing, 11, at: 1))  // confirmation snap
        let result = clock.sync(to: reading(.playing, 12.02, at: 2))  // 20 ms off
        #expect(result.snapped == false)
    }

    @Test func snapsOnASeekAndConfirmsOnce() {
        var clock = PlaybackClock()
        _ = clock.sync(to: reading(.playing, 10, at: 0))
        _ = clock.sync(to: reading(.playing, 11, at: 1))
        #expect(clock.sync(to: reading(.playing, 40, at: 2)).snapped)        // the seek
        #expect(clock.needsConfirmation)
        #expect(clock.sync(to: reading(.playing, 40.45, at: 2.3)).snapped)   // confirmation
        #expect(clock.sync(to: reading(.playing, 41.15, at: 3)).snapped == false)
    }

    @Test func staleReadingAfterPlayIsCorrected() {
        var clock = PlaybackClock()
        _ = clock.sync(to: reading(.paused, 10, at: 0))
        _ = clock.sync(to: reading(.playing, 10, at: 1))     // same position: still stalled
        #expect(clock.isRunning == false)
        _ = clock.sync(to: reading(.playing, 10.3, at: 1.5)) // moving: start
        _ = clock.sync(to: reading(.playing, 10.6, at: 1.8)) // confirmation
        #expect(abs(clock.position(at: start + .seconds(2.8)) - 11.6) < 0.0001)
    }

    @Test func bufferingFreezesTheClock() {
        var clock = PlaybackClock()
        _ = clock.sync(to: reading(.playing, 0.5, at: 0))
        _ = clock.sync(to: reading(.playing, 0.8, at: 0.3))
        _ = clock.sync(to: reading(.playing, 0.8, at: 1.3))  // "playing" but not moving
        #expect(clock.isRunning == false)
        #expect(clock.position(at: start + .seconds(5)) == 0.8)
    }
}
