import Foundation

/// One timed line of lyrics. An empty `text` marks an instrumental gap.
nonisolated struct LyricLine: Hashable, Sendable {
    var time: Double  // seconds from the start of the song
    var text: String
    /// Enhanced LRC only: the line cut at each `<mm:ss.xx>` tag, with that tag's time.
    /// A piece without a space before it continues the same word (syllable data).
    var pieces: [Piece]? = nil

    nonisolated struct Piece: Hashable, Sendable {
        var time: Double
        var text: String
    }
}

/// Lyrics with a time for every line, sorted by time.
nonisolated struct SyncedLyrics: Hashable, Sendable {
    var lines: [LyricLine]

    /// The index of the line being sung at `time`, or nil before the first line.
    /// Binary search: the last line whose time is ≤ `time`.
    func index(at time: Double) -> Int? {
        var low = 0, high = lines.count
        while low < high {
            let mid = (low + high) / 2
            if lines[mid].time <= time { low = mid + 1 } else { high = mid }
        }
        return low == 0 ? nil : low - 1
    }
}

/// Parses LRC files: `[mm:ss.xx] text` (risk B8).
///
/// Handles several timestamps on one line, 1–3 digit fractions, `[offset:±ms]`,
/// metadata tags such as `[ar:…]` (ignored), unsorted lines, blank lines,
/// Windows line endings and `<mm:ss.xx>` word timings (kept in `pieces`).
nonisolated enum LRCParser {
    static func parse(_ lrc: String) -> SyncedLyrics {
        var lines: [LyricLine] = []
        var offset = 0.0  // seconds; positive means "show lyrics earlier"

        for rawLine in lrc.split(whereSeparator: \.isNewline) {
            var rest = Substring(rawLine)
            var times: [Double] = []
            // Read every leading [tag].
            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                if let time = timestamp(tag) {
                    times.append(time)
                } else if tag.lowercased().hasPrefix("offset:"), let ms = Double(tag.dropFirst(7).trimmingCharacters(in: .whitespaces)) {
                    offset = ms / 1000
                }
                rest = rest[rest.index(after: close)...]
            }
            var text = removingWordTimings(rest).trimmingCharacters(in: .whitespaces)
            if isBreakNote(text) { text = ""; rest = "" }  // nobody sings "(Instrumental)"
            // Word tags are absolute times, so they only fit a line with one timestamp.
            let pieces = times.count == 1 ? wordPieces(rest, lineTime: times[0]) : nil
            lines += times.map { LyricLine(time: $0, text: text, pieces: pieces) }
        }

        // Stable sort, so lines with the same time keep their file order.
        let sorted = lines.enumerated()
            .sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }
            .map { entry in
                let line = entry.element
                return LyricLine(time: max(0, line.time - offset), text: line.text,
                                 pieces: line.pieces?.map { .init(time: max(0, $0.time - offset), text: $0.text) })
            }
        return SyncedLyrics(lines: sorted)
    }

    /// "mm:ss", "mm:ss.x", "mm:ss.xx", "mm:ss.xxx" (also with ":" before the fraction).
    static func timestamp(_ tag: Substring) -> Double? {
        let parts = tag.split(separator: ":", maxSplits: 1)
        guard parts.count == 2, let minutes = Int(parts[0]) else { return nil }
        let secondsPart = parts[1].replacingOccurrences(of: ":", with: ".")
        guard let seconds = Double(secondsPart), seconds < 60,
              secondsPart.allSatisfy({ $0.isNumber || $0 == "." }) else { return nil }
        return Double(minutes) * 60 + seconds
    }

    /// `<00:12.30>Hold <00:12.80>on <00:13.10>morn<00:13.40>ing <00:14.00>` → pieces.
    /// Text before the first tag starts at the line time; a last tag with no text after
    /// it is the end of the last piece (kept as an empty piece). Nil without word tags,
    /// or when the tags don't fit the line (out of order, before the line).
    static func wordPieces(_ text: Substring, lineTime: Double) -> [LyricLine.Piece]? {
        let tag = /<(\d+:\d+(?:[.:]\d+)?)>/
        guard text.contains(tag) else { return nil }
        var pieces: [LyricLine.Piece] = []
        var time = lineTime
        var rest = text
        while let match = rest.firstMatch(of: tag) {
            let before = String(rest[..<match.range.lowerBound])
            if !before.isEmpty || !pieces.isEmpty { pieces.append(.init(time: time, text: before)) }
            guard let next = timestamp(match.output.1) else { return nil }
            time = next
            rest = rest[match.range.upperBound...]
        }
        pieces.append(.init(time: time, text: String(rest)))
        // Leading spaces of the line don't matter; drop empty pieces except the last (end time).
        pieces = pieces.enumerated().filter { !$0.element.text.isEmpty || $0.offset == pieces.count - 1 }.map(\.element)
        let times = pieces.map(\.time)
        guard let first = times.first, first >= lineTime - 0.5, zip(times, times.dropFirst()).allSatisfy({ $0 <= $1 }),
              pieces.contains(where: { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }) else { return nil }
        return pieces
    }

    /// A note about the music rather than words: "(Instrumental)", "[Instrumental break]", "♪".
    private static func isBreakNote(_ text: String) -> Bool {
        if !text.isEmpty, text.allSatisfy({ "♪♫🎵🎶 ".contains($0) }) { return true }
        return text.lowercased().contains(/^[(\[{*].*\b(instrumental|strumentale|interlude|guitar solo)\b.*[)\]}*]$/)
    }

    private static func removingWordTimings(_ text: Substring) -> String {
        String(text.replacing(/<\d+:\d+(?:[.:]\d+)?>/, with: ""))
    }
}
