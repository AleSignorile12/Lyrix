import Foundation
import Testing
@testable import LyricsVisualizer

/// "Follow the singer": the fill waits in pauses and learns lines it has heard.
struct VoiceTimingTests {
    /// 4 one-syllable words in 4 s, then the next line.
    private let lines = [
        WordTiming.estimated("go now go home", start: 10, nextLine: 14),
        WordTiming.estimated("stay", start: 14, nextLine: 16),
        WordTiming.estimated("go now go home", start: 16, nextLine: 20),
        WordTiming.estimated("end", start: 20, nextLine: 22),
    ]

    /// Sings the given stretches, in 20 ms frames, and returns the last version of each line.
    private func sing(_ spans: [ClosedRange<Double>], from start: Double, to end: Double,
                      in session: inout VoiceSession) -> [Int: WordLine] {
        var latest: [Int: WordLine] = [:]
        for frame in Int((start * 50).rounded())..<Int((end * 50).rounded()) {
            let time = Double(frame) / 50
            let voiced = spans.contains { $0.contains(time + 0.01) }
            latest.merge(session.hear(from: time, to: time + 0.02, voiced: voiced, shownAt: time + 0.15 + WordTiming.leadIn)) { $1 }
        }
        return latest
    }

    @Test func wordsWaitWhileTheSingerPauses() throws {
        var session = VoiceSession(lines: lines)
        // Two words at the typical 4 a second, then silence.
        let line = try #require(sing([10...10.5], from: 10, to: 12, in: &session)[0])
        #expect(line.words[0].start < 10.2)
        #expect(line.words[1].end < 10.8)
        // The third had just begun on screen when the silence was noticed: it finishes.
        #expect(line.words[2].end < 11)
        #expect(line.words[3].start > 1000)  // still waiting after 1.5 s of silence
    }

    @Test func wordsGoOnWhenTheSingerComesBack() throws {
        var session = VoiceSession(lines: lines)
        let line = try #require(sing([10...10.5, 12...12.5], from: 10, to: 12.7, in: &session)[0])
        #expect(line.words[3].start > 12 && line.words[3].start < 12.5)
        #expect(line.words[3].end < 13)
    }

    @Test func aWordThatHasBegunIsFinished() {
        var head = VoicePlayhead(line: WordTiming.estimated("remember me", start: 0, nextLine: 8), pace: 4)
        head.advance(to: 0.1, voiced: true)  // less than half a syllable
        for step in 6...100 { head.advance(to: Double(step) / 50, voiced: false) }
        #expect(head.current.words[0].end < 1)
        #expect(head.current.words[1].start > 1000)
    }

    @Test func aLineIsFinishedEvenIfTheVoiceWasMissed() throws {
        var session = VoiceSession(lines: lines)
        let line = try #require(sing([], from: 10, to: 13.98, in: &session)[0])
        #expect(line.words.allSatisfy { $0.start < 14.2 })
    }

    @Test func aHeardLineIsReplayedWithItsRealPauses() throws {
        var session = VoiceSession(lines: lines)
        let spans = [10.4...11.0, 12.6...13.2]
        _ = sing(spans, from: 10, to: 14.1, in: &session)
        let line = session.lines[0]
        #expect(abs(line.words[0].start - 10.4) < 0.05)
        #expect(abs(line.words[1].end - 11.0) < 0.05)
        #expect(abs(line.words[2].start - 12.6) < 0.05)  // not just before the pause
        // Saved and loaded again: the same.
        let data = try JSONEncoder().encode(session.activity)
        let loaded = try JSONDecoder().decode(VoiceActivity.self, from: data)
        #expect(VoiceSession(lines: lines, activity: loaded).lines[0] == line)
    }

    @Test func aChorusUsesTheTimingOfTheFirstOne() {
        var session = VoiceSession(lines: lines)
        _ = sing([10.4...11.0, 12.6...13.2], from: 10, to: 14.1, in: &session)
        #expect(abs(session.lines[2].words[2].start - 18.6) < 0.05)
        #expect(session.lines[2].end == lines[2].end)
        #expect(session.lines[1].words == VoiceSession(lines: lines).lines[1].words)  // others stay estimated
    }

    @Test func aPartlyHeardLineIsNotLearned() {
        var session = VoiceSession(lines: lines)
        _ = sing([12.6...13.2], from: 12, to: 14.1, in: &session)
        #expect(session.knownCount == 0)
    }

    /// What the user called glitches: lit words going dark, words jumping.
    @Test func theFillNeverGoesBackAndNeverJumps() {
        // Stops in the middle of words, starts late, short sounds, one missed line.
        for spans in [[10.1...10.7, 11.5...12.6], [10.9...11.0, 11.2...11.3, 12.0...13.9], [], [9.5...14.0], [10.4...10.45]] {
            var session = VoiceSession(lines: lines)
            var line = session.lines[0]
            var before = 0.0
            for frame in 480..<690 {  // from before the line starts
                let time = Double(frame) / 50
                let shownAt = time + 0.15 + WordTiming.leadIn
                // The screen, just before and just after the new times arrive.
                func fill(_ line: WordLine, at time: Double) -> Double { line.words.reduce(0) { $0 + $1.fill(at: time) } }
                let shown = fill(line, at: shownAt)
                #expect(shown >= before - 1e-6, "went back at \(time) in \(spans)")
                if let new = session.hear(from: time, to: time + 0.02, voiced: spans.contains { $0.contains(time + 0.01) },
                                          shownAt: shownAt)[0] { line = new }
                let after = fill(line, at: shownAt)
                #expect(abs(after - shown) < 0.02, "jumped by \(after - shown) at \(time) in \(spans)")
                before = after
            }
            #expect(before > 3.9, "unfinished in \(spans)")
        }
    }

    @Test func aLineWaitsForTheSingerFromItsFirstMoment() {
        var session = VoiceSession(lines: lines)
        // While the line before is on, the next one is already set to wait.
        let changes = sing([10...10.5], from: 10, to: 11, in: &session)
        #expect(changes[1]?.words.allSatisfy { $0.start > 1000 } == true)
    }

    @Test func detectorHearsAVoiceButNotWhatIsolationLeavesBehind() {
        var detector = VoiceDetector()
        func share(voice: Float, mix: Float, frames: Int) -> Double {
            Double((0..<frames).filter { _ in detector.hear(voice: voice, mix: mix) }.count) / Double(frames)
        }
        #expect(share(voice: -55, mix: -15, frames: 200) == 0)     // instrumental intro
        #expect(share(voice: -20, mix: -14, frames: 50) == 1)      // singing
        #expect(share(voice: -50, mix: -15, frames: 50) == 0)      // pause
        #expect(share(voice: -24, mix: -14, frames: 50) == 1)      // softer singing
        #expect(share(voice: -55, mix: -15, frames: 3000) == 0)    // a minute without voice
    }

    @Test func activityMergesConsonantsButKeepsPauses() {
        var activity = VoiceActivity()
        activity.add(from: 0, to: 1, voiced: true)
        activity.add(from: 1, to: 1.08, voiced: false)
        activity.add(from: 1.08, to: 2, voiced: true)
        activity.add(from: 2, to: 2.5, voiced: false)
        activity.add(from: 2.5, to: 3, voiced: true)
        #expect(activity.spans.map(\.start) == [0, 2.5])
        #expect(activity.spans.map(\.end) == [2, 3])
        #expect(activity.covers(0, 3) && !activity.covers(0, 4))
        // Heard again, this time with a pause there.
        activity.add(from: 0.5, to: 0.9, voiced: false)
        #expect(activity.spans.count == 3)
    }
}
