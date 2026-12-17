import Testing
@testable import LyricsVisualizer

/// Owner requirement 3 (brief §5). All lyrics here are made up.
struct WordTimingTests {
    @Test(arguments: [("hold", 1), ("morning", 2), ("one", 1), ("are", 1), ("light", 1), ("time", 1), ("little", 2),
                      ("beautiful", 3), ("a", 1), ("—", 1), ("1999", 4)])
    func estimatesEnglishSyllables(word: String, expected: Int) {
        #expect(WordTiming.syllableCount(word, english: true) == expected)
    }

    @Test(arguments: [("amore", 3), ("cuore", 2), ("notte", 2), ("canzone", 3)])
    func estimatesItalianSyllables(word: String, expected: Int) {
        #expect(WordTiming.syllableCount(word, english: false) == expected)
    }

    @Test func detectsTheLanguageOncePerSong() {
        let italian = LRCParser.parse("[00:01.00]Questa notte il cuore canta ancora\n[00:04.00]E la canzone non finisce mai")
        #expect(!WordTiming.isEnglish(italian.lines.map(\.text).joined(separator: " ")))
        #expect(WordLyrics(italian).lines.count == 2)
    }

    @Test func sharesTheLineBySyllables() {
        // 1 + 1 + 2 syllables over 2 s: 0.5 s per syllable.
        let line = WordTiming.estimated("Hold on morning", start: 10, nextLine: 12)
        #expect(line.level == .line)
        #expect(line.words.map(\.text) == ["Hold", "on", "morning"])
        // 4 syllables in 2 s would be 0.5 s each; capped at 0.4 s, then a pause.
        #expect(line.words.map(\.start) == [10, 10.4, 10.8])
        #expect(abs((line.words.last?.end ?? 0) - 11.6) < 1e-9)
        #expect(line.end == 12)
        #expect(line.words.allSatisfy { $0.isEstimated })
    }

    @Test func capsTheLastWordBeforeALongPause() {
        // 2 words, 20 s until the next line: syllables are capped, the last word at 1.2 s.
        let line = WordTiming.estimated("go home", start: 0, nextLine: 20)
        #expect(line.words[0].duration == WordTiming.longestSyllable)
        #expect(line.words[1].duration <= WordTiming.lastWordCap)
        #expect(line.end == 20)
    }

    @Test func fillsLinearlyInsideAWord() {
        let word = WordTiming.estimated("light", start: 1, nextLine: 1.4).words[0]
        #expect(word.fill(at: 0.9) == 0)
        #expect(abs(word.fill(at: 1.2) - 0.5) < 1e-9)
        #expect(word.fill(at: 2) == 1)
    }

    @Test func readsWordTagsAsWordSync() throws {
        let lyrics = LRCParser.parse("[00:01.00]<00:01.00>Hold <00:01.50>on <00:01.80>tight <00:02.60>\n[00:05.00]Next")
        let line = WordTiming.line(0, of: lyrics)
        #expect(line.level == .word)
        #expect(line.words.map(\.text) == ["Hold", "on", "tight"])
        #expect(line.words.map(\.start) == [1, 1.5, 1.8])
        #expect(abs(line.words[2].end - 2.6) < 1e-9)  // the closing tag ends the last word
        #expect(lyrics.lines[0].text == "Hold on tight")
        #expect(WordLyrics(lyrics).level == .word)
    }

    @Test func readsSyllableTags() throws {
        // "morn" + "ing" without a space between them = one word, two syllables.
        let lyrics = LRCParser.parse("[00:10.00]<00:10.00>the <00:10.50>morn<00:11.00>ing <00:13.00>")
        let line = WordTiming.line(0, of: lyrics)
        #expect(line.level == .syllable)
        let morning = try #require(line.words.last)
        #expect(morning.text == "morning")
        #expect(morning.parts.map(\.text) == ["morn", "ing"])
        // Half way through "morn" (4 of 7 letters): 2/7 filled. "ing" is held for 2 s.
        #expect(abs(morning.fill(at: 10.75) - 2.0 / 7) < 1e-9)
        #expect(abs(morning.fill(at: 12) - (4 + 1.5) / 7) < 1e-9)
    }

    @Test func ignoresWordTagsThatDoNotFitTheLine() {
        // Tags out of order: fall back to estimating.
        let lyrics = LRCParser.parse("[00:10.00]<00:12.00>one <00:11.00>two\n[00:14.00]x")
        #expect(lyrics.lines[0].pieces == nil)
        #expect(WordTiming.line(0, of: lyrics).level == .line)
    }

    @Test func appliesTheFileOffsetToWordTags() {
        let lyrics = LRCParser.parse("[offset:500]\n[00:02.00]<00:02.00>a <00:03.00>b")
        #expect(lyrics.lines[0].pieces?.map(\.time) == [1.5, 2.5])
    }

    @Test func findsTheWordBeingSung() {
        let line = WordTiming.estimated("one two three", start: 0, nextLine: 3)
        #expect(line.wordIndex(at: -0.1) == nil)
        #expect(line.wordIndex(at: 0) == 0)
        #expect(line.wordIndex(at: 0.5) == 1)  // 0.4 s a syllable
        #expect(line.wordIndex(at: 2.99) == 2)
    }

    @Test func groupsVeryShortWordsIntoOneBeat() {
        let lyrics = LRCParser.parse("[00:00.00]<00:00.00>in <00:00.05>the <00:00.10>night <00:01.00>")
        let beats = WordTiming.beats(of: WordTiming.line(0, of: lyrics))
        #expect(beats.map(\.text) == ["in the night"])
        #expect(beats[0].start == 0 && abs(beats[0].end - 1) < 1e-9)
    }

    @Test func lineOnlyLinesProgressWordByWord() {
        let line = WordLyrics(LRCParser.parse("[00:10.00]Hold on to the light\n[00:14.00]Next")).lines[0]
        #expect(line.level == .line)
        #expect(line.words.count == 5)
        #expect(zip(line.words, line.words.dropFirst()).allSatisfy { $0.end <= $1.start + 1e-9 && $0.start < $1.start })
    }

    @Test func splitsWordsIntoRealSyllables() {
        #expect(WordTiming.syllables(of: "beautiful", language: "en") == ["beau", "ti", "ful"])
        #expect(WordTiming.syllables(of: "amore", language: "it") == ["a", "mo", "re"])
        #expect(WordTiming.syllables(of: "esplorando", language: "it") == ["es", "plo", "ran", "do"])
        let word = WordTiming.estimated("beautiful", start: 0, nextLine: 1.2).words[0]
        #expect(word.parts.map(\.text) == ["beau", "ti", "ful"])
        #expect(abs(word.parts[1].start - 0.4) < 1e-9 && abs(word.parts[2].start - 0.8) < 1e-9)
    }

    @Test func breathesAfterACommaInsideALine() {
        let plain = WordTiming.estimated("go now go", start: 0, nextLine: 10)
        let comma = WordTiming.estimated("go now, go", start: 0, nextLine: 10)
        // Same first two words; after the comma the third waits a 0.8-syllable breath.
        #expect(abs(comma.words[2].start - plain.words[2].start - 0.8 * WordTiming.longestSyllable) < 1e-9)
    }
}
