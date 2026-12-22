import Foundation
import Testing
@testable import LyricsVisualizer

struct WidgetSnapshotTests {
    private let sample = WidgetSnapshot(
        trackTitle: "Paper Lanterns",
        artist: "Demo Artist",
        album: "Demo",
        isPlaying: true,
        position: 5.0,
        duration: 30.0,
        capturedAt: Date(timeIntervalSince1970: 1_000),
        offset: 0,
        lines: [
            WidgetLine(time: 2.0, text: "First line"),
            WidgetLine(time: 8.0, text: "Second line"),
            WidgetLine(time: 14.0, text: "Third line"),
        ],
        accent: WidgetRGB(r: 0.5, g: 0.3, b: 0.2),
        artworkJPEG: nil
    )

    @Test func activeLinesTrackPlaybackTimeAndContext() {
        let first = sample.activeLines(at: Date(timeIntervalSince1970: 996))  // clamped to position 5s
        #expect(first.previous == nil)
        #expect(first.current == "First line")
        #expect(first.next == "Second line")

        let second = sample.activeLines(at: Date(timeIntervalSince1970: 1_004)) // 5 + 4 = 9s
        #expect(second.previous == "First line")
        #expect(second.current == "Second line")
        #expect(second.next == "Third line")

        let last = sample.activeLines(at: Date(timeIntervalSince1970: 1_012)) // 5 + 12 = 17s
        #expect(last.previous == "Second line")
        #expect(last.current == "Third line")
        #expect(last.next == nil)
    }

    @Test func scheduledEntriesAdvanceAndResetAtEndOfSong() {
        let now = Date(timeIntervalSince1970: 1_000) // song at 5.0s
        let leadIn = WidgetSnapshot.defaultRenderLeadIn
        let entries = sample.scheduledEntries(from: now)
        // now (5s -> First), 8s (+3s - leadIn -> Second), 14s (+9s - leadIn -> Third), 30s (+25s -> end-of-song title reset)
        #expect(entries.count == 4)
        #expect(entries[0].current == "First line")
        #expect(entries[1].current == "Second line")
        #expect(entries[1].previous == "First line")
        #expect(abs(entries[1].date.timeIntervalSince(now) - (3.0 - leadIn)) < 0.01)
        #expect(entries[2].current == "Third line")
        #expect(abs(entries[2].date.timeIntervalSince(now) - (9.0 - leadIn)) < 0.01)
        #expect(entries[3].current == "Paper Lanterns")
        #expect(entries[3].next == "Demo Artist")
        #expect(abs(entries[3].date.timeIntervalSince(now) - 25.0) < 0.01)
    }

    @Test func pausedSnapshotEmitsSingleStaticEntry() {
        var paused = sample
        paused.isPlaying = false
        let entries = paused.scheduledEntries(from: Date(timeIntervalSince1970: 1_000))
        #expect(entries.count == 1)
        #expect(entries[0].current == "First line")
    }

    @Test func vinylTurnsOnTicksOnlyAtOneSteadySpeed() {
        let now = Date(timeIntervalSince1970: 1_000.25) // song at 5.25 s
        let entries = sample.scheduledEntries(from: now, maxEntries: 40, spinStepSeconds: 1.0)
        let ticks = entries.dropFirst().filter { $0.spinDuration > 0 }
        #expect(ticks.count >= 20)
        // Every tick: one second apart, the same 36° turn, taking the same second.
        for (earlier, later) in zip(ticks, ticks.dropFirst()) {
            #expect(abs(later.date.timeIntervalSince(earlier.date) - 1.0) < 0.001)
            #expect(later.vinylDegrees - earlier.vinylDegrees == 36)
            #expect(later.spinDuration == 1.0)
        }
        // Every other entry is a lyric change: it never moves the record.
        for (earlier, later) in zip(entries, entries.dropFirst()) where later.spinDuration == 0 {
            #expect(later.vinylDegrees == earlier.vinylDegrees)
        }
    }

    /// What the widgets use: a turn every 2 s, each animated over the full 2 s at 36°/s, so one
    /// turn ends as the next starts and the record never sits still.
    @Test func widgetSpinTurnsEveryTwoSecondsWithoutGaps() {
        let now = Date(timeIntervalSince1970: 1_000.25)
        let entries = sample.scheduledEntries(from: now, maxEntries: 40, spinStepSeconds: WidgetSnapshot.spinStep)
        let ticks = entries.dropFirst().filter { $0.spinDuration > 0 }
        #expect(ticks.count >= 10)
        for (earlier, later) in zip(ticks, ticks.dropFirst()) {
            let gap = later.date.timeIntervalSince(earlier.date)
            #expect(abs(gap - 2.0) < 0.001)
            #expect(later.spinDuration == gap)  // the turn fills the gap: no pause
            #expect(later.vinylDegrees - earlier.vinylDegrees == 72)  // 36°/s
        }
        for (earlier, later) in zip(entries, entries.dropFirst()) where later.spinDuration == 0 {
            #expect(later.vinylDegrees == earlier.vinylDegrees)
        }
    }

    /// The Vinyl widget's own timeline: only turns, every one the same, even across lyric changes.
    @Test func vinylWidgetTimelineHasSpinStepsOnly() {
        let now = Date(timeIntervalSince1970: 1_000.25)
        let entries = sample.spinEntries(from: now)
        #expect(entries.count >= 10)
        for (earlier, later) in zip(entries.dropFirst(), entries.dropFirst(2)) {
            #expect(abs(later.date.timeIntervalSince(earlier.date) - WidgetSnapshot.spinStep) < 0.001
                    || later.current == sample.trackTitle)  // or the end-of-song entry
            #expect(later.spinDuration > 0)
            #expect(later.vinylDegrees > earlier.vinylDegrees)
        }
    }

    /// The lyrics widget's timeline: lyric changes only, and the record in it never moves.
    @Test func lyricsWidgetTimelineNeverTurnsTheRecord() {
        let entries = sample.scheduledEntries(from: Date(timeIntervalSince1970: 1_000.25))
        #expect(entries.allSatisfy { $0.spinDuration == 0 })
        #expect(Set(entries.dropLast().map(\.vinylDegrees)).count == 1)
    }

    @Test func lyricChangesKeepTheirExactTimesWhileSpinning() {
        let now = Date(timeIntervalSince1970: 1_000.25) // song at 5.25 s
        let leadIn = WidgetSnapshot.defaultRenderLeadIn
        let entries = sample.scheduledEntries(from: now, maxEntries: 40, spinStepSeconds: 1.0)
        for (line, time) in [("Second line", 8.0), ("Third line", 14.0)] {
            let first = entries.first { $0.current == line }
            let expected = time - 5.25 - leadIn
            #expect(first != nil)
            // Exact, or at most 0.12 s off when it rides on a tick: never a second late.
            #expect(abs((first?.date.timeIntervalSince(now) ?? -1) - expected) <= 0.12)
        }
    }

    @Test func spinTicksContinueEvenWithoutLyrics() {
        var instrumental = sample
        instrumental.lines = []
        let now = Date(timeIntervalSince1970: 1_000)
        let entries = instrumental.scheduledEntries(from: now, maxEntries: 30, spinStepSeconds: 1.0)
        #expect(entries.count >= 20)
        #expect(entries.dropFirst().allSatisfy { $0.spinDuration > 0 })
        #expect(entries[5].vinylDegrees > entries[4].vinylDegrees)
    }

    @Test func pauseHoldsTheAngleAndPlayCarriesOn() {
        let now = Date(timeIntervalSince1970: 1_000)
        let playing = sample.scheduledEntries(from: now, maxEntries: 30, spinStepSeconds: 1.0)
        var paused = sample
        paused.isPlaying = false
        paused.position = 9.4
        let held = paused.scheduledEntries(from: now.addingTimeInterval(600), spinStepSeconds: 1.0)
        #expect(held.count == 1)
        #expect(held[0].vinylDegrees == WidgetSnapshot.vinylDegrees(atSongTime: 9.4, step: 1.0))
        // The playing timeline had the same angle at 9.4 s of song time.
        let atSameMoment = playing.last { $0.songTime <= 9.4 }
        #expect(atSameMoment?.vinylDegrees == held[0].vinylDegrees)
    }

    @Test func snapshotRoundTripsThroughDiskStore() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("widget-snapshot-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        WidgetSnapshotStore.save(sample, to: tempURL)
        let loaded = WidgetSnapshotStore.load(from: tempURL)
        #expect(loaded == sample)
    }
}
