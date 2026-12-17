import Foundation
import Testing
@testable import LyricsVisualizer

/// Core #7 (timing offset) and Core #8 (text size): the small maths behind the controls.
struct TimingOffsetTests {
    let song = LyricsQuery(title: "Song", artist: "Artist", duration: 200.4)

    /// A fresh, empty defaults domain for each test.
    func makeOffsets() -> (TimingOffsets, UserDefaults) {
        let suite = "TimingOffsetTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        return (TimingOffsets(defaults: defaults), defaults)
    }

    @Test func stepsWithoutFloatingPointNoise() {
        var offset = 0.0
        for _ in 0..<3 { offset = TimingOffsets.adjusted(offset, by: TimingOffsets.step) }
        #expect(offset == 0.3)  // not 0.30000000000000004
        #expect(TimingOffsets.adjusted(0.3, by: -0.1) == 0.2)
    }

    @Test func clampsToTheRange() {
        #expect(TimingOffsets.adjusted(9.95, by: 0.1) == 10)
        #expect(TimingOffsets.adjusted(-10, by: -0.1) == -10)
    }

    @Test func remembersPerSongAndIgnoresCase() {
        let (offsets, _) = makeOffsets()
        offsets.setOffset(0.4, for: song)
        #expect(offsets.offset(for: LyricsQuery(title: "SONG", artist: "artist", duration: 199.6)) == 0.4)
        #expect(offsets.offset(for: LyricsQuery(title: "Other", artist: "Artist", duration: 200)) == 0)
    }

    @Test func resettingRemovesTheEntry() {
        let (offsets, defaults) = makeOffsets()
        offsets.setOffset(-0.2, for: song)
        offsets.setOffset(0, for: song)
        #expect(offsets.offset(for: song) == 0)
        #expect((defaults.dictionary(forKey: "timingOffsets") ?? [:]).isEmpty)
    }

    @Test func textScaleStaysInRange() {
        #expect(TextScale.adjusted(1.0, by: 0.1) == 1.1)
        #expect(TextScale.adjusted(2.5, by: 0.1) == 2.5)
        #expect(TextScale.adjusted(0.7, by: -0.1) == 0.7)
    }
}
