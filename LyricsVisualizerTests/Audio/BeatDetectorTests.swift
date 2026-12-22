import AVFoundation
import Foundation
import Testing
@testable import LyricsVisualizer

struct BeatDetectorTests {
    /// A 55 Hz kick every `gap` seconds over a quiet hi-hat hiss, fed in 512-sample buffers.
    private func beats(gap: Double, seconds: Double = 8, loud: Bool = true) -> [Double] {
        let rate = 48_000.0
        var detector = BeatDetector(sampleRate: rate)
        let total = Int(seconds * rate)
        var found: [Double] = []
        var start = 0
        while start < total {
            let count = min(512, total - start)
            let base = start
            let times = detector.hear(count: count) { i in
                guard loud else { return 0 }
                let t = Double(base + i) / rate
                let since = t.truncatingRemainder(dividingBy: gap)
                let kick = since < 0.12 ? sin(2 * .pi * 55 * since) * exp(-since * 25) : 0
                let hiss = (Double((base + i) * 7919 % 1000) / 1000 - 0.5) * 0.02
                return Float(kick * 0.8 + hiss)
            }
            found += times.map { $0 + Double(base) / rate }
            start += count
        }
        return found
    }

    @Test func findsEveryKickAt120BPM() {
        let found = beats(gap: 0.5)
        #expect(found.count >= 15 && found.count <= 16)
        let gaps = zip(found.dropFirst(), found).map { $0 - $1 }
        #expect(gaps.allSatisfy { abs($0 - 0.5) < 0.03 })
    }

    @Test func neverFasterThanAboutThreeTimesASecond() {
        let found = beats(gap: 0.125)  // 8 hits a second
        let gaps = zip(found.dropFirst(), found).map { $0 - $1 }
        #expect(gaps.allSatisfy { $0 >= BeatDetector.minimumGap - 0.001 })
    }

    @Test func silenceHasNoBeats() {
        #expect(beats(gap: 0.5, loud: false).isEmpty)
    }

    @Test func followsGuitarSoloWithoutBass() {
        let rate = 48_000.0
        var detector = BeatDetector(sampleRate: rate)
        let total = Int(4.0 * rate)
        var found: [Double] = []
        var peakLevel: Float = 0
        var start = 0
        // Melodic guitar-like notes (660 Hz + 1320 Hz harmonic) every 0.6 s, zero bass.
        while start < total {
            let count = min(512, total - start)
            let base = start
            let times = detector.hear(count: count) { i in
                let t = Double(base + i) / rate
                let since = t.truncatingRemainder(dividingBy: 0.6)
                let env = since < 0.35 ? exp(-since * 8) : 0
                let note = sin(2 * .pi * 660 * t) * 0.6 + sin(2 * .pi * 1320 * t) * 0.3
                return Float(note * env * 0.6)
            }
            peakLevel = max(peakLevel, detector.kick)
            found += times.map { $0 + Double(base) / rate }
            start += count
        }
        #expect(detector.heardSound)
        #expect(peakLevel > 0.3)
        #expect(found.count >= 5)
    }

    @Test func shuffleChoiceRoundTrips() {
        let chosen: Set<StageVisual> = [.prism, .silk, .halftone]
        #expect(StageVisual.set(from: StageVisual.text(from: chosen)) == chosen)
        #expect(StageVisual.text(from: chosen) == "silk,prism,halftone")
        #expect(StageVisual.set(from: "silk,unknown") == [.silk])
    }

    /// Regression test (16 Dec): the Core Audio callback runs on a background queue and must
    /// never assert MainActor isolation when a beat fires.
    @Test func audioHandlerRunsOffMainQueueWithoutCrashing() async throws {
        let levels = PulseLevels()
        let handler = MusicPulse.makeBufferHandler(levels: levels)
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
        let queue = DispatchQueue(label: "BeatDetectorTests.audio")

        await withCheckedContinuation { done in
            queue.async {
                let frameCount: AVAudioFrameCount = 512
                let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
                buffer.frameLength = frameCount
                let left = buffer.floatChannelData![0], right = buffer.floatChannelData![1]
                // Feed 2 seconds of 120 BPM kicks so multiple beats trigger `beats.map`.
                let totalBuffers = 188
                for b in 0..<totalBuffers {
                    let base = b * Int(frameCount)
                    for i in 0..<Int(frameCount) {
                        let t = Double(base + i) / 48_000.0
                        let since = t.truncatingRemainder(dividingBy: 0.5)
                        let s = Float(since < 0.12 ? sin(2 * .pi * 55 * since) * exp(-since * 25) * 0.8 : 0)
                        left[i] = s
                        right[i] = s
                    }
                    handler(buffer, mach_absolute_time())
                }
                done.resume()
            }
        }

        let snap = levels.snapshot()
        #expect(snap.heardSound)
        #expect(snap.beats >= 3)
    }
}
