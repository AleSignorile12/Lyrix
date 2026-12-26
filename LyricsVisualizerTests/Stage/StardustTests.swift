import AppKit
import simd
import Testing
@testable import LyricsVisualizer

struct StardustTests {
    private let size = CGSize(width: 800, height: 400)

    @Test func wordBecomesStrokesInsideTheBox() throws {
        let shape = try #require(StardustShapes.word("HELLO", font: NSFont.boldSystemFont(ofSize: 100), in: size, count: 1500))
        #expect(shape.samples.count == 1500)
        #expect(!shape.spins)
        for sample in shape.samples {
            #expect((0...Float(size.width)).contains(sample.point.x))
            #expect((0...Float(size.height)).contains(sample.point.y))
            #expect((0...1).contains(sample.along))
        }
        // Spread across the whole word, so the fill can sweep it from left to right.
        #expect(shape.samples.map(\.along).min()! < 0.05)
        #expect(shape.samples.map(\.along).max()! > 0.95)
    }

    @Test func someWordsBecomePictures() {
        #expect(StardustShapes.picture(for: "Love,")?.symbol == "heart.fill")
        #expect(StardustShapes.picture(for: "cuore")?.symbol == "heart.fill")
        #expect(StardustShapes.picture(for: "forever")?.symbol == "infinity")
        #expect(StardustShapes.picture(for: "lovely") == nil)
        #expect(StardustShapes.picture(for: "the") == nil)
        #expect(StardustShapes.picture(for: "l'amore")?.symbol == "heart.fill")  // Italian elision
        #expect(StardustShapes.picture(for: "my heart")?.symbol == "heart.fill")  // quick words sung together
    }

    @Test func everyPictureDraws() throws {
        for entry in StardustShapes.pictures {
            // Small, so drawing all of them stays quick and doesn't crowd other tests off the CPU.
            let shape = StardustShapes.picture(entry.symbol, in: CGSize(width: 160, height: 90), count: 150)
            #expect(shape != nil, "\(entry.symbol) has no drawing")
            // An ink outline around the coloured inside.
            #expect(shape?.samples.contains { $0.tint == .ink } == true)
            #expect(shape?.samples.contains { $0.tint == .picture } == true)
        }
    }

    @Test func breaksBecomeASpinningRecord() {
        let shape = StardustShapes.record(in: size, count: 1000)
        #expect(shape.spins)
        #expect(shape.samples.count == 1000)
        #expect(shape.samples.contains { $0.tint == .accent })  // the label
        let center = SIMD2(Float(size.width), Float(size.height)) / 2
        #expect(shape.samples.allSatisfy { simd_distance($0.point, center) <= Float(size.height) / 2 })
    }
}

struct StardustMotionTests {
    @Test func everyPictureMoves() {
        let size = CGSize(width: 800, height: 400)
        let point = SIMD2<Float>(300, 150)
        for entry in StardustShapes.pictures {
            let motion = StardustMotion.of(entry.symbol)
            #expect(motion != .none, "\(entry.symbol) stands still")
            // Lands where it was sampled, then moves.
            #expect(simd_distance(motion.apply(point, in: size, time: 0, phase: 0.3), point) < 0.01)
            let later = (1...40).map { motion.apply(point, in: size, time: Float($0) * 0.07, phase: 0.3) }
            #expect(later.contains { simd_distance($0, point) > 1 }, "\(entry.symbol) doesn't move")
        }
    }
}

struct StardustBreakTests {
    @Test func shortPausesKeepTheLastWord() {
        // Next line 19 s after the last word: never the record, at any moment of the pause.
        for song in stride(from: 10.0, to: 29.0, by: 0.1) {
            #expect(!StardustField.isBreak(song: song, wordEnd: 10, nextStart: 29))
        }
    }

    @Test func longBreaksShowTheRecordInTheMiddleOnly() {
        #expect(!StardustField.isBreak(song: 19.5, wordEnd: 10, nextStart: 40))  // only 9.5 s of quiet so far
        #expect(StardustField.isBreak(song: 20.5, wordEnd: 10, nextStart: 40))
        #expect(!StardustField.isBreak(song: 38, wordEnd: 10, nextStart: 40))    // the voice is about to come back
        #expect(!StardustField.isBreak(song: 18, wordEnd: 10, nextStart: nil))
        #expect(StardustField.isBreak(song: 21, wordEnd: 10, nextStart: nil))     // the end of the song
    }
}

@MainActor
struct StardustBlankLineTests {
    private func word(_ text: String, _ start: Double, _ end: Double) -> TimedWord {
        TimedWord(text: text, start: start, end: end, parts: [.init(text: text, start: start, end: end)], isEstimated: false)
    }

    private func line(_ words: [TimedWord], start: Double, end: Double) -> WordLine {
        WordLine(words: words, level: .word, start: start, end: end)
    }

    private func scene(_ line: WordLine?, next: WordLine?) -> StardustField.Scene {
        StardustField.Scene(line: line, next: next, font: .boldSystemFont(ofSize: 100), ink: .white, dim: .gray,
                            accent: .orange, isDark: true, showsPictures: false)
    }

    /// A blank line between two verses close together must not bring up the record.
    @Test func blankLineBetweenVersesKeepsTheLastWord() {
        let field = StardustField()
        let verse = line([word("hello", 8, 10)], start: 8, end: 12)
        let blank = line([], start: 12, end: 16)
        let nextVerse = line([word("again", 16, 17)], start: 16, end: 18)
        #expect(field.target(song: 9, scene: scene(verse, next: nextVerse)).0.hasPrefix("w "))
        for song in stride(from: 12.0, to: 15.8, by: 0.2) {
            #expect(field.target(song: song, scene: scene(blank, next: nextVerse)).0 != "record", "record at \(song)")
        }
    }

    @Test func aLongBreakStillGetsTheRecord() {
        let field = StardustField()
        let verse = line([word("hello", 8, 10)], start: 8, end: 12)
        let blank = line([], start: 12, end: 45)
        let nextVerse = line([word("again", 45, 46)], start: 45, end: 47)
        _ = field.target(song: 9, scene: scene(verse, next: nextVerse))
        #expect(field.target(song: 15, scene: scene(blank, next: nextVerse)).0 != "record")
        #expect(field.target(song: 25, scene: scene(blank, next: nextVerse)).0 == "record")
    }

    /// Opening, resizing or going full screen: the strokes are the word at once, never spread
    /// across the stage while macOS animates the window.
    @Test func aNewSizeShowsTheWordAtOnce() {
        let field = StardustField()
        let verse = line([word("hello", 8, 10), word("there", 10, 11)], start: 8, end: 12)
        let nextVerse = line([word("again", 16, 17)], start: 16, end: 18)
        func prepare(_ width: Double, song: Double, _ now: WordLine) {
            field.prepare(size: CGSize(width: width, height: width / 2), now: song, song: song,
                          scene: scene(now, next: nextVerse), instant: false, still: false)
        }
        prepare(800, song: 9, verse)
        #expect(field.isInPlace)
        prepare(1000, song: 9.1, verse)
        #expect(field.isInPlace)
        prepare(1000, song: 10, verse)  // the next word still flies in
        #expect(!field.isInPlace)
        prepare(1200, song: 13, line([], start: 12, end: 16))  // between two lines
        #expect(field.isInPlace)
    }
}
