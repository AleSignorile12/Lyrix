import Foundation
import NaturalLanguage

/// How precise the word timing is (brief §5, "Best data wins"). Shown on the Home card.
nonisolated enum SyncLevel: String, Sendable {
    case syllable = "Syllable sync"
    case word = "Word sync"
    /// Only line times: words and syllables are timed by a guess (or by the voice, when
    /// "follow the singer" is on).
    case line = "Line sync (estimated)"
}

/// One word with its own start and end, and its syllables when the data has them.
nonisolated struct TimedWord: Hashable, Sendable {
    var text: String
    var start: Double
    var end: Double
    /// Syllables (or the whole word as one part). The fill moves piecewise-linearly
    /// between their boundaries, so a held syllable holds the fill.
    var parts: [Part]
    /// True when the times were estimated from the line (drawn the same, flagged on Home).
    var isEstimated: Bool
    /// The estimated length, kept when the voice retimes the word, so layouts that group
    /// or emphasise words by length don't reshuffle while the line is being sung.
    var layoutLength: Double?
    var layoutDuration: Double { layoutLength ?? duration }

    nonisolated struct Part: Hashable, Sendable {
        var text: String
        var start: Double
        var end: Double
    }

    var duration: Double { end - start }

    /// How much of the word has been sung at `time`: 0 before it starts, 1 after it ends.
    func fill(at time: Double) -> Double {
        guard time > start else { return 0 }
        guard time < end else { return 1 }
        let total = parts.reduce(0) { $0 + $1.text.count }
        guard parts.count > 1, total > 0 else { return (time - start) / max(duration, 0.001) }
        var before = 0
        for part in parts {
            if time < part.end {
                let inPart = max(0, min(1, (time - part.start) / max(part.end - part.start, 0.001)))
                return (Double(before) + inPart * Double(part.text.count)) / Double(total)
            }
            before += part.text.count
        }
        return 1
    }
}

/// A line split into timed words: what every layout draws (brief §5).
nonisolated struct WordLine: Hashable, Sendable {
    var words: [TimedWord]
    var level: SyncLevel
    var start: Double
    var end: Double
    /// How long one syllable lasts in the estimate, to count syllables back from times.
    var syllable = WordTiming.typicalSyllable

    /// The word being sung at `time`: the last one that has started. Nil before the first.
    func wordIndex(at time: Double) -> Int? {
        words.lastIndex { $0.start <= time }
    }
}

/// Every line of a song as words, built once when the lyrics arrive.
nonisolated struct WordLyrics: Hashable, Sendable {
    var lines: [WordLine]
    var level: SyncLevel

    init(_ lyrics: SyncedLyrics) {
        let language = WordTiming.language(of: lyrics.lines.map(\.text).joined(separator: "\n"))
        lines = lyrics.lines.indices.map { WordTiming.line($0, of: lyrics, language: language) }
        level = lines.contains { $0.level == .syllable } ? .syllable
            : lines.contains { $0.level == .word } ? .word : .line
    }
}

/// Builds `WordLine`s from line-timed or word-timed LRC (brief §5, starting values).
nonisolated enum WordTiming {
    /// Words light up a little before they're heard, which feels on time.
    static let leadIn = 0.02
    /// The last word never holds longer than this, so a pause before the next line
    /// doesn't smear the end of the line.
    static let lastWordCap = 1.2
    /// Estimated syllables never last longer than this. Pop singing runs about 4–6
    /// syllables a second, and when a line has spare time singers usually sing at their
    /// pace and then pause, so the guess finishes early and waits rather than crawling.
    static let longestSyllable = 0.4
    /// A comma, semicolon or colon inside a line: a short breath, in syllable units.
    static let commaPause = 0.8
    /// Without a next line, assume this much time per syllable.
    static let typicalSyllable = 0.3

    /// The words of `lyrics.lines[index]`, ending where the next line starts.
    static func line(_ index: Int, of lyrics: SyncedLyrics, language: String = "en") -> WordLine {
        let line = lyrics.lines[index]
        let next = lyrics.lines.indices.contains(index + 1) ? lyrics.lines[index + 1].time : nil
        if let pieces = line.pieces, let timed = fromPieces(pieces, lineStart: line.time, nextLine: next) {
            return timed
        }
        return estimated(line.text, start: line.time, nextLine: next, language: language)
    }

    /// Plain LRC: share the line's time between its syllables. Words are split into
    /// real syllables (macOS hyphenation), so the fill moves syllable by syllable.
    static func estimated(_ text: String, start: Double, nextLine: Double?, language: String = "en") -> WordLine {
        let texts = text.split(whereSeparator: \.isWhitespace).map(String.init)
        let english = language == "en"
        let syllables = texts.map { syllableCount($0, english: english) }
        // A breath after a comma counts like most of a syllable.
        let pauses = texts.map { word in word.last.map { ",;:".contains($0) } == true ? commaPause : 0 }
        let total = Double(syllables.reduce(0, +)) + pauses.dropLast().reduce(0, +)
        guard total > 0 else { return WordLine(words: [], level: .line, start: start, end: nextLine ?? start) }
        let available = (nextLine ?? start + total * typicalSyllable) - start
        let perSyllable = min(max(available, 0.1) / total, longestSyllable)
        var time = start
        var words: [TimedWord] = []
        for (index, word) in texts.enumerated() {
            var length = Double(syllables[index]) * perSyllable
            if index == texts.count - 1 { length = min(length, lastWordCap) }
            words.append(TimedWord(text: word, start: time, end: time + length,
                                   parts: syllableParts(word, start: time, end: time + length, language: language),
                                   isEstimated: true))
            time += length + pauses[index] * perSyllable
        }
        return WordLine(words: words, level: .line, start: start, end: nextLine ?? time, syllable: perSyllable)
    }

    /// The word's syllables with their share of [start, end] (by spoken syllables, so
    /// "tonight", which hyphenation leaves whole, still counts as two).
    static func syllableParts(_ word: String, start: Double, end: Double, language: String) -> [TimedWord.Part] {
        let pieces = syllables(of: word, language: language)
        let english = language == "en"
        let weights = pieces.map { Double(syllableCount($0, english: english && $0 == pieces.last)) }
        let total = max(weights.reduce(0, +), 1)
        var time = start
        return zip(pieces, weights).map { piece, weight in
            let length = (end - start) * weight / total
            defer { time += length }
            return TimedWord.Part(text: piece, start: time, end: time + length)
        }
    }

    /// "beautiful" → beau·ti·ful. Uses the system hyphenation dictionary for the
    /// language; hyphenation never cuts near the ends of a word, so outside English the
    /// pieces are cut further between vowel groups ("amo" → a·mo, "re" stays).
    static func syllables(of word: String, language: String) -> [String] {
        let string = word as NSString
        let locale = Locale(identifier: language) as CFLocale
        var cuts: [Int] = []
        if CFStringIsHyphenationAvailableForLocale(locale) {
            var index = string.length
            while index > 0 {
                var hyphen: UTF32Char = 0
                let at = CFStringGetHyphenationLocationBeforeIndex(word as CFString, index, CFRange(location: 0, length: string.length),
                                                                    0, locale, &hyphen)
                guard at != kCFNotFound, at > 0, at < index else { break }
                cuts.insert(at, at: 0)
                index = at
            }
        }
        var pieces: [String] = []
        var last = 0
        for cut in cuts + [string.length] where cut > last {
            pieces.append(string.substring(with: NSRange(location: last, length: cut - last)))
            last = cut
        }
        if language == "en" { return pieces.isEmpty ? [word] : pieces }
        return pieces.flatMap(splitByVowels)
    }

    /// Cuts between vowel groups the way Italian and Spanish do: one consonant goes
    /// with the next vowel (a·mo), two or more are split after the first (es·plo).
    private static func splitByVowels(_ piece: String) -> [String] {
        let vowels = Set("aeiouyàáâäèéêëìíîïòóôöùúûüAEIOUYÀÈÉÌÒÙ")
        let characters = Array(piece)
        var cuts: [Int] = []
        var lastVowelEnd: Int?
        var index = 0
        while index < characters.count {
            guard vowels.contains(characters[index]) else { index += 1; continue }
            if let end = lastVowelEnd {
                let consonants = index - end
                let cut = consonants <= 1 ? end : end + 1
                if consonants > 0, cut > (cuts.last ?? 0) { cuts.append(cut) }
            }
            while index < characters.count, vowels.contains(characters[index]) { index += 1 }
            lastVowelEnd = index
        }
        var result: [String] = []
        var last = 0
        for cut in cuts + [characters.count] where cut > last {
            result.append(String(characters[last..<cut]))
            last = cut
        }
        return result.isEmpty ? [piece] : result
    }

    /// Enhanced LRC: a piece starting with a space starts a new word; a piece without
    /// one continues the word (a syllable). A piece holding several words shares its
    /// time between them by length.
    static func fromPieces(_ pieces: [LyricLine.Piece], lineStart: Double, nextLine: Double?) -> WordLine? {
        var words: [TimedWord] = []
        var current: [TimedWord.Part] = []
        func finishWord() {
            guard let first = current.first, let last = current.last else { return }
            words.append(TimedWord(text: current.map(\.text).joined(), start: first.start, end: last.end,
                                   parts: current, isEstimated: false))
            current = []
        }
        for (index, piece) in pieces.enumerated() {
            let end = index + 1 < pieces.count ? pieces[index + 1].time
                : min(nextLine ?? piece.time + lastWordCap, piece.time + lastWordCap)
            let chunks = piece.text.split(separator: " ", omittingEmptySubsequences: false)
            let letters = Double(max(chunks.reduce(0) { $0 + $1.count }, 1))
            var time = piece.time
            for (chunkIndex, chunk) in chunks.enumerated() {
                if chunkIndex > 0 { finishWord() }  // a space came before this chunk
                guard !chunk.isEmpty else { continue }
                let length = (end - piece.time) * Double(chunk.count) / letters
                current.append(.init(text: String(chunk), start: time, end: time + length))
                time += length
            }
        }
        finishWord()
        guard !words.isEmpty else { return nil }
        let level: SyncLevel = words.contains { $0.parts.count > 1 } ? .syllable : .word
        return WordLine(words: words, level: level, start: lineStart, end: nextLine ?? words.last!.end)
    }

    /// The lyrics' language code ("en", "it", …), detected once per song. English drops
    /// a silent final "e" ("time"); Italian doesn't ("amore"). Hyphenation needs it too.
    static func language(of text: String) -> String {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        return (recognizer.dominantLanguage ?? .english).rawValue
    }

    static func isEnglish(_ text: String) -> Bool { language(of: text) == "en" }

    /// A simple syllable estimate: groups of vowels, at least one per word. Works well
    /// enough for English and Italian.
    static func syllableCount(_ word: String, english: Bool = true) -> Int {
        let letters = word.lowercased().filter(\.isLetter)
        guard !letters.isEmpty else { return word.contains(where: \.isNumber) ? word.filter(\.isNumber).count : 1 }
        let vowels = Set("aeiouyàáâäèéêëìíîïòóôöùúûü")
        var count = 0
        var previousWasVowel = false
        for character in letters {
            let isVowel = vowels.contains(character)
            if isVowel && !previousWasVowel { count += 1 }
            previousWasVowel = isVowel
        }
        if english, letters.count >= 3, letters.hasSuffix("e"), !letters.hasSuffix("le"), count > 1,
           let beforeE = letters.dropLast().last, !vowels.contains(beforeE) {
            count -= 1
        }
        return max(count, 1)
    }

    /// For the Word layout: very short words (under ~150 ms, "in the") join the next
    /// word into one beat so the screen doesn't flicker.
    static func beats(of line: WordLine, shortest: Double = 0.15) -> [TimedWord] {
        var beats: [TimedWord] = []
        var pending: TimedWord?
        for word in line.words {
            if var held = pending {
                held.text += " " + word.text
                held.layoutLength = held.layoutDuration + word.layoutDuration
                held.end = word.end
                held.parts += word.parts
                held.isEstimated = held.isEstimated || word.isEstimated
                pending = nil
                if held.layoutDuration < shortest { pending = held } else { beats.append(held) }
            } else if word.layoutDuration < shortest {
                pending = word
            } else {
                beats.append(word)
            }
        }
        if let pending { beats.append(pending) }
        return beats
    }
}
