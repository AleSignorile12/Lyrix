import Testing
@testable import LyricsVisualizer

/// Risk B8: one test per messy-LRC case. All lyrics here are made up.
struct LRCParserTests {
    @Test func parsesSimpleLines() {
        let lyrics = LRCParser.parse("""
        [00:01.00]First line
        [00:04.50]Second line
        """)
        #expect(lyrics.lines == [LyricLine(time: 1, text: "First line"), LyricLine(time: 4.5, text: "Second line")])
    }

    @Test func repeatsALineWithSeveralTimestamps() {
        let lyrics = LRCParser.parse("[00:10.00][01:30.00]Chorus\n[00:20.00]Verse")
        #expect(lyrics.lines.map(\.time) == [10, 20, 90])
        #expect(lyrics.lines.map(\.text) == ["Chorus", "Verse", "Chorus"])
    }

    @Test(arguments: [
        ("[00:01.5]a", 1.5),
        ("[00:01.50]a", 1.5),
        ("[00:01.500]a", 1.5),
        ("[00:01]a", 1.0),
        ("[00:01:50]a", 1.5),
        ("[02:03.25]a", 123.25),
    ])
    func readsEveryFractionFormat(line: String, expected: Double) throws {
        let time = try #require(LRCParser.parse(line).lines.first?.time)
        #expect(abs(time - expected) < 0.0001)
    }

    @Test func ignoresMetadataAndHonoursOffset() {
        let lyrics = LRCParser.parse("""
        [ar:Some Artist]
        [ti:Some Title]
        [offset:+500]
        [00:02.00]Line
        """)
        // A positive offset shows lyrics earlier.
        #expect(lyrics.lines == [LyricLine(time: 1.5, text: "Line")])
    }

    @Test func sortsUnsortedLinesAndKeepsGaps() {
        let lyrics = LRCParser.parse("[00:09.00]Later\r\n\r\n[00:03.00]Earlier\r\n[00:06.00]\r\nNo timestamp here")
        #expect(lyrics.lines == [
            LyricLine(time: 3, text: "Earlier"),
            LyricLine(time: 6, text: ""),  // instrumental gap
            LyricLine(time: 9, text: "Later"),
        ])
    }

    @Test func removesWordTimings() {
        let lyrics = LRCParser.parse("[00:01.00]<00:01.00>Hello <00:01.40>there")
        #expect(lyrics.lines.first?.text == "Hello there")
    }

    @Test(arguments: [("(Instrumental)", true), ("(Outro: Instrumental)", true), ("♪", true),
                      ("(hey, hey)", false), ("Instrumental words", false)])
    func notesAboutTheMusicAreBreaks(text: String, isBreak: Bool) {
        #expect(LRCParser.parse("[00:10.00]\(text)").lines.first?.text == (isBreak ? "" : text))
    }

    @Test func keepsNonLatinText() {
        let lyrics = LRCParser.parse("[00:01.00]こんにちは 世界\n[00:02.00]مرحبا")
        #expect(lyrics.lines.map(\.text) == ["こんにちは 世界", "مرحبا"])
    }

    @Test func returnsNothingForPlainText() {
        #expect(LRCParser.parse("just some words\nno tags").lines.isEmpty)
    }
}

/// The lookup the highlight depends on.
struct LineLookupTests {
    let lyrics = SyncedLyrics(lines: [
        LyricLine(time: 5, text: "a"),
        LyricLine(time: 10, text: "b"),
        LyricLine(time: 15, text: "c"),
    ])

    @Test func noLineBeforeTheFirst() {
        #expect(lyrics.index(at: 0) == nil)
        #expect(lyrics.index(at: 4.999) == nil)
    }

    @Test func switchesExactlyAtALinesTime() {
        #expect(lyrics.index(at: 5) == 0)
        #expect(lyrics.index(at: 9.999) == 0)
        #expect(lyrics.index(at: 10) == 1)
    }

    @Test func staysOnTheLastLine() {
        #expect(lyrics.index(at: 15) == 2)
        #expect(lyrics.index(at: 999) == 2)
    }

    @Test func emptyLyricsHaveNoLine() {
        #expect(SyncedLyrics(lines: []).index(at: 3) == nil)
    }
}
