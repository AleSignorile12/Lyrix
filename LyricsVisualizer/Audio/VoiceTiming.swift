import Foundation

/// Stretches of song time in which somebody sings, as heard in the player's sound.
/// Only these times are kept, never audio.
nonisolated struct VoiceActivity: Hashable, Sendable, Codable {
    struct Span: Hashable, Sendable, Codable {
        var start: Double
        var end: Double
    }
    /// In order, not overlapping.
    private(set) var spans: [Span] = []
    /// The stretches listened to, sung or not: without this, "no voice" and "never
    /// heard" would look the same.
    private(set) var heard: [Span] = []

    /// Gaps shorter than this are consonants, not pauses.
    static let shortestPause = 0.12

    mutating func add(from start: Double, to end: Double, voiced: Bool) {
        guard end > start else { return }
        // The clock re-anchors by up to ~0.1 s now and then: not a gap.
        Self.insert(Span(start: start, end: end), into: &heard, joining: 0.15)
        // What is heard now replaces what an earlier play found there.
        Self.cut(start, end, from: &spans)
        if voiced { Self.insert(Span(start: start, end: end), into: &spans, joining: Self.shortestPause) }
    }

    func covers(_ start: Double, _ end: Double) -> Bool {
        heard.contains { $0.start <= start + 0.1 && $0.end >= end - 0.1 }
    }

    func spans(from start: Double, to end: Double) -> [Span] {
        spans.compactMap {
            let clipped = Span(start: max($0.start, start), end: min($0.end, end))
            return clipped.end - clipped.start > 0.04 ? clipped : nil
        }
    }

    private static func insert(_ span: Span, into list: inout [Span], joining gap: Double) {
        var merged = span
        let first = list.firstIndex { $0.end >= span.start - gap } ?? list.count
        var last = first
        while last < list.count, list[last].start <= span.end + gap {
            merged.start = min(merged.start, list[last].start)
            merged.end = max(merged.end, list[last].end)
            last += 1
        }
        list.replaceSubrange(first..<last, with: [merged])
    }

    private static func cut(_ start: Double, _ end: Double, from list: inout [Span]) {
        guard let last = list.last, last.end > start else { return }  // the usual case: new sound at the end
        list = list.flatMap { span -> [Span] in
            guard span.end > start, span.start < end else { return [span] }
            return [Span(start: span.start, end: start), Span(start: end, end: span.end)].filter { $0.end - $0.start > 0.001 }
        }
    }
}

/// Decides, every 20 ms, whether somebody sings, from the level of the isolated voice.
nonisolated struct VoiceDetector: Sendable {
    static let frame = 0.02
    private var peak: Float = -100
    private var mix: Float = -100
    private(set) var isVoiced = false

    /// Levels in dB: the voice after isolation, and the whole song.
    mutating func hear(voice: Float, mix level: Float) -> Bool {
        mix = max(level, mix - 0.1)                                            // falls 5 dB/s
        peak = max(voice, peak - 0.02)                                         // falls 1 dB/s
        // The usual level of the voice sets the bar, but what isolation leaves behind in
        // an instrumental part (far below the song) never counts as a voice.
        let reference = max(peak, mix - 8)
        isVoiced = voice > reference - (isVoiced ? 22 : 17) && voice > -65
        return isVoiced
    }
}

/// Moves through one line only while the singer sings (the "live" case: the rest of the
/// line hasn't been heard yet). Past word times stay fixed, so the fill never jumps back.
nonisolated struct VoicePlayhead: Sendable {
    /// Syllables per second while singing, until the song has shown its own pace.
    static let typicalPace = 4.0
    /// Where words wait while the singer pauses: far enough to never start by themselves.
    static let waiting = 3600.0

    private let original: WordLine
    private var line: WordLine
    /// Each part's length in syllables, and the word it belongs to.
    private let units: [(word: Int, part: Int, length: Double)]
    private var index = 0
    private var progress = 0.0  // syllables done in `units[index]`
    private(set) var time: Double
    private let songPace: Double

    init(line: WordLine, pace: Double) {
        original = line
        self.line = line
        songPace = pace
        time = line.start
        units = VoiceTiming.units(of: line)
        predict(voiced: false)
    }

    var isDone: Bool { index >= units.count }

    /// Joining the line half way (a seek, or the app just started): trust the estimate
    /// for the part that wasn't heard.
    mutating func skip(to now: Double) {
        while !isDone, original.words[units[index].word].parts[units[index].part].end <= now { index += 1 }
        time = max(now, time)
        predict(voiced: false)
    }

    /// Moves to `now`, during which the singer was (or wasn't) singing.
    mutating func advance(to now: Double, voiced: Bool) {
        let step = now - time
        guard step > 0 else { return }
        let rate = pace
        var budget = moves(voiced: voiced) ? step * rate : 0
        var clock = time
        while budget > 0, !isDone {
            let unit = units[index]
            if progress == 0 { mark(unit, start: clock) }
            let left = unit.length - progress
            if budget < left { progress += budget; break }
            budget -= left
            clock += left / rate
            mark(unit, end: clock)
            progress = 0
            index += 1
            if !moves(voiced: voiced) { break }  // the word is finished: now wait
        }
        time = now
        predict(voiced: moves(voiced: voiced))
    }

    /// The line with everything sung so far at its real time and the rest predicted.
    var current: WordLine { line }

    /// Nobody breathes in the middle of a word: one that has begun is finished. And when
    /// the line is about to end, finish it even if the voice was missed.
    private func moves(voiced: Bool) -> Bool {
        if isDone { return false }
        return voiced || !isWordStart || neededPace > max(songPace * 1.5, 7)
    }

    private var isWordStart: Bool { !isDone && units[index].part == 0 && progress == 0 }

    /// The song's pace, or faster when the line would otherwise not fit before the next.
    private var pace: Double { min(max(songPace, neededPace), 15) }

    private var neededPace: Double {
        let left = units[min(index, units.count)...].reduce(0) { $0 + $1.length } - progress
        // Done a bit before the next line: the screen is ahead of what was heard.
        return left / max(original.end - 0.25 - time, 0.1)
    }

    private mutating func predict(voiced: Bool) {
        guard !isDone else { return }
        let rate = pace
        var clock = voiced ? time : time + Self.waiting
        for position in index..<units.count {
            let done = position == index ? progress : 0
            // A syllable in progress keeps the part already filled, whatever the pace.
            mark(units[position], start: clock - done / rate)
            clock += (units[position].length - done) / rate
            mark(units[position], end: clock)
        }
    }

    private mutating func mark(_ unit: (word: Int, part: Int, length: Double), start: Double) {
        line.words[unit.word].parts[unit.part].start = start
        if unit.part == 0 { line.words[unit.word].start = start }
    }

    private mutating func mark(_ unit: (word: Int, part: Int, length: Double), end: Double) {
        line.words[unit.word].parts[unit.part].end = end
        if unit.part == line.words[unit.word].parts.count - 1 { line.words[unit.word].end = end }
    }
}

nonisolated enum VoiceTiming {
    /// A line already heard in full (a second play, a seek back): its syllables spread
    /// over the time actually sung, skipping the pauses.
    static func replayed(_ line: WordLine, voice: VoiceActivity) -> WordLine? {
        let units = units(of: line)
        let spans = voice.spans(from: line.start, to: line.end)
        let total = units.reduce(0) { $0 + $1.length }
        let sung = spans.reduce(0) { $0 + $1.end - $1.start }
        guard total > 0, sung > 0.1 else { return nil }
        let rate = total / sung
        guard (0.8...14).contains(rate) else { return nil }  // the voice was missed, or isn't this line

        func time(_ amount: Double, endOfSpan: Bool) -> Double {
            var left = amount / rate
            for span in spans {
                let length = span.end - span.start
                if left < length - 1e-6 || (endOfSpan && left <= length + 1e-6) { return span.start + left }
                left -= length
            }
            return spans.last?.end ?? line.end
        }
        // Words begin at pauses' ends, not just before them: snap a word boundary that
        // falls close to a pause onto it.
        var boundaries: [Double] = []  // in syllables, at each unit's start
        var done = 0.0
        for unit in units { boundaries.append(done); done += unit.length }
        boundaries.append(done)
        var knots: [(Double, Double)] = [(0, 0)]  // (syllables, sung syllables)
        var passed = 0.0
        for span in spans.dropLast() {
            passed += (span.end - span.start) * rate
            let words = units.indices.filter { units[$0].part == 0 && $0 > 0 }.map { boundaries[$0] }
            guard let nearest = words.min(by: { abs($0 - passed) < abs($1 - passed) }),
                  nearest > knots.last!.0 + 0.01 else { continue }
            knots.append((nearest, passed))
        }
        knots.append((total, total))
        func warped(_ amount: Double) -> Double {
            for (a, b) in zip(knots, knots.dropFirst()) where amount <= b.0 + 1e-9 {
                return a.1 + (amount - a.0) / max(b.0 - a.0, 1e-9) * (b.1 - a.1)
            }
            return total
        }
        var result = line
        for (position, unit) in units.enumerated() {
            let start = time(warped(boundaries[position]), endOfSpan: false)
            let end = max(start, time(warped(boundaries[position + 1]), endOfSpan: true))
            result.words[unit.word].parts[unit.part].start = start
            result.words[unit.word].parts[unit.part].end = end
            if unit.part == 0 { result.words[unit.word].start = start }
            result.words[unit.word].end = end
        }
        return result
    }

    /// The song's pace from the lines heard so far: the middle value, so a line with
    /// held notes or backing vocals doesn't set it. Nil until two lines were heard.
    static func pace(of lines: [WordLine], voice: VoiceActivity) -> Double? {
        let paces = lines.compactMap { line -> Double? in
            guard !line.words.isEmpty, voice.covers(line.start, line.end) else { return nil }
            let sung = voice.spans(from: line.start, to: line.end).reduce(0) { $0 + $1.end - $1.start }
            let total = units(of: line).reduce(0) { $0 + $1.length }
            return sung > 0.3 ? total / sung : nil
        }.sorted()
        guard paces.count >= 2 else { return nil }
        return min(max(paces[paces.count / 2], 1.5), 9)
    }

    static func units(of line: WordLine) -> [(word: Int, part: Int, length: Double)] {
        line.words.enumerated().flatMap { word, timed in
            timed.parts.indices.map { part in
                (word, part, max(timed.parts[part].end - timed.parts[part].start, 0.001) / max(line.syllable, 0.001))
            }
        }
    }
}

/// Follows one song: feed it what is heard, it answers with the lines whose word times
/// changed. Knows nothing about audio or views, so tests can drive it.
nonisolated struct VoiceSession: Sendable {
    private let estimates: [WordLine]
    private let texts: [String]
    private(set) var activity: VoiceActivity
    private var known: [Int: WordLine] = [:]
    private var head: VoicePlayhead?
    private var index: Int?
    /// The last version of each line that was shown.
    private var published: [Int: WordLine] = [:]
    private(set) var pace: Double?

    init(lines: [WordLine], activity: VoiceActivity = VoiceActivity()) {
        estimates = lines.map { line in
            var line = line
            for word in line.words.indices { line.words[word].layoutLength = line.words[word].duration }
            return line
        }
        texts = lines.map { $0.words.map(\.text).joined(separator: " ").lowercased() }
        self.activity = activity
        for line in estimates.indices { learn(line) }
        pace = VoiceTiming.pace(of: estimates, voice: activity)
    }

    /// How many lines have their real timing, not a guess.
    var knownCount: Int { known.count }
    /// Every line, with the best timing known so far.
    var lines: [WordLine] { estimates.indices.map { known[$0] ?? estimates[$0] } }

    /// - Parameter shownAt: the song time on screen right now. It's a little ahead of what
    ///   was heard, and nothing already lit at that time may go dark again.
    mutating func hear(from start: Double, to end: Double, voiced: Bool, shownAt: Double) -> [Int: WordLine] {
        activity.add(from: start, to: end, voiced: voiced)
        var changes: [Int: WordLine] = [:]
        let now = estimates.lastIndex { $0.start <= end }
        if now != index {
            if let index { changes = finish(index) }
            index = now
            head = nil
            // The next line waits for the singer from its very first moment. (It used to
            // start with the estimate and go dark again 0.15 s later.)
            let next = (now ?? -1) + 1
            if estimates.indices.contains(next), known[next] == nil, !estimates[next].words.isEmpty {
                let waiting = VoicePlayhead(line: estimates[next], pace: pace ?? VoicePlayhead.typicalPace).current
                published[next] = waiting
                changes[next] = waiting
            }
        }
        guard let now, known[now] == nil, !estimates[now].words.isEmpty else { return changes }
        // A new line, or a jump inside it.
        if head == nil || abs(start - head!.time) > 0.5 {
            head = VoicePlayhead(line: estimates[now], pace: pace ?? VoicePlayhead.typicalPace)
            if start - estimates[now].start > 0.3 { head!.skip(to: start) }
        }
        head!.advance(to: end, voiced: voiced)
        let shown = published[now] ?? estimates[now]
        let line = head!.current.continuing(shown, at: shownAt)
        if published[now] == nil || Self.differs(shown, line, at: shownAt) {
            published[now] = line
            changes[now] = line
        }
        return changes
    }

    /// The line is over: keep its real timing for replays, and for the same words later on.
    private mutating func finish(_ line: Int) -> [Int: WordLine] {
        pace = VoiceTiming.pace(of: estimates, voice: activity) ?? pace
        guard known[line] == nil else { return [:] }
        let before = Set(known.keys)
        learn(line)
        return known.filter { !before.contains($0.key) }
    }

    private mutating func learn(_ line: Int) {
        let estimate = estimates[line]
        guard !estimate.words.isEmpty, activity.covers(estimate.start, estimate.end),
              let real = VoiceTiming.replayed(estimate, voice: activity) else { return }
        known[line] = real
        // A chorus comes back sung nearly the same way.
        for twin in estimates.indices where twin != line && texts[twin] == texts[line] && known[twin] == nil {
            var copy = real.delayed(by: estimates[twin].start - estimate.start)
            guard copy.words.last!.end <= estimates[twin].end + 0.3 else { continue }
            (copy.start, copy.end) = (estimates[twin].start, estimates[twin].end)
            known[twin] = copy
        }
    }

    /// Different enough to see: a word due within 2 s moved by more than 30 ms.
    private static func differs(_ a: WordLine, _ b: WordLine, at now: Double) -> Bool {
        let horizon = now + 2
        return zip(a.words, b.words).contains { old, new in
            zip(old.parts, new.parts).contains {
                abs(min($0.start, horizon) - min($1.start, horizon)) > 0.03 || abs(min($0.end, horizon) - min($1.end, horizon)) > 0.03
            }
        }
    }
}

nonisolated extension WordLine {
    /// Fastest a syllable may light up when the fill has to catch up with the singer.
    private static let catchUp = 0.06

    /// This timing, adjusted so it takes over from `shown` at `time` without a visible
    /// break: what is lit stays lit, a syllable in progress goes on from where it is, and
    /// syllables that are already late run through quickly instead of jumping.
    func continuing(_ shown: WordLine, at time: Double) -> WordLine {
        var line = self
        var free = -Double.infinity  // when the fill is done with the syllables so far
        for word in line.words.indices {
            for part in line.words[word].parts.indices {
                let old = shown.words[word].parts[part]
                var new = line.words[word].parts[part]
                if old.end <= time {
                    new = old
                } else if old.start < time {
                    let filled = (time - old.start) / (old.end - old.start)
                    // The singer stopped: finish the syllable as planned, then wait.
                    let target = new.end - time > 5 ? old.end : new.end
                    new.end = max(target, time + (1 - filled) * Self.catchUp)
                    new.start = time - filled / max(1 - filled, 0.001) * (new.end - time)
                } else {
                    let length = new.end - new.start
                    if new.start < time || new.start < free {
                        let late = max(time, free) - new.start
                        new.start += late
                        new.end = max(new.end, new.start + min(length, Self.catchUp))
                    }
                }
                free = max(free, new.end)
                line.words[word].parts[part] = new
            }
            line.words[word].start = line.words[word].parts.first!.start
            line.words[word].end = line.words[word].parts.last!.end
        }
        return line
    }

    /// The same line with every word (not the line itself) moved in time.
    func delayed(by seconds: Double) -> WordLine {
        var line = self
        for word in line.words.indices {
            line.words[word].start += seconds
            line.words[word].end += seconds
            for part in line.words[word].parts.indices {
                line.words[word].parts[part].start += seconds
                line.words[word].parts[part].end += seconds
            }
        }
        return line
    }
}
