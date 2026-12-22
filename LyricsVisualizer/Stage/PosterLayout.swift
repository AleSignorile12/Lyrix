import AppKit
import CoreText
import SwiftUI

/// Sets a line like a poster: broken into rows, each scaled to fill the full width.
/// Widths and heights come from the letters' real outlines, so rows line up optically on
/// both edges and stack tightly whatever the typeface.
@MainActor
enum PosterLayout {
    struct Row: Hashable {
        var words: Range<Int>
        var fontSize: CGFloat
        var tracking: CGFloat  // extra space between letters, to reach both margins
        var x: CGFloat         // where the text starts, so its first letter's edge is at 0
        var baseline: CGFloat  // from the block's top
        var top: CGFloat
        var height: CGFloat
    }
    struct Block: Hashable {
        var rows: [Row] = []
        var size = CGSize.zero
    }
    private struct Key: Hashable {
        var words: [String]
        var typeface: Typeface
        var box: CGSize
    }

    static let maxRows = 5
    private static var cache: [Key: Block] = [:]

    static func block(_ words: [String], typeface: Typeface, in box: CGSize) -> Block {
        let key = Key(words: words, typeface: typeface, box: box)
        if let known = cache[key] { return known }
        if cache.count > 200 { cache.removeAll() }
        let block = compute(words, typeface: typeface, in: box)
        cache[key] = block
        return block
    }

    private static func compute(_ words: [String], typeface: Typeface, in box: CGSize) -> Block {
        guard !words.isEmpty, box.width > 1, box.height > 1 else { return Block() }
        // Long lines: pair words up first, so there are never too many ways to break them.
        var units = words.indices.map { $0..<($0 + 1) }
        while units.count > 12 {
            let shortest = units.indices.dropLast().min {
                length(units[$0], words) + length(units[$0 + 1], words) < length(units[$1], words) + length(units[$1 + 1], words)
            }!
            units[shortest] = units[shortest].lowerBound..<units[shortest + 1].upperBound
            units.remove(at: shortest + 1)
        }
        // The outline of every possible row, at 1 pt.
        let font = typeface.nsFont(size: 100)
        var outlines: [Range<Int>: CGRect] = [:]
        for first in units.indices {
            for last in first..<units.count {
                let range = units[first].lowerBound..<units[last].upperBound
                let line = CTLineCreateWithAttributedString(NSAttributedString(
                    string: words[range].joined(separator: " "), attributes: [.font: font]))
                let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
                outlines[range] = CGRect(x: bounds.minX / 100, y: bounds.minY / 100,
                                         width: max(bounds.width / 100, 0.01), height: max(bounds.height / 100, 0.01))
            }
        }

        var best: (score: Double, block: Block) = (-1, Block())
        // Every way to cut the line into at most `maxRows` rows. Rows that reach both
        // margins always win, then the block that fills the height best.
        func place(_ rows: [Range<Int>]) {
            let tightest = box.height * 0.03, loosest = box.height * 0.07
            let gaps = CGFloat(rows.count - 1)
            let sizes = rows.map { box.width / outlines[$0]!.width }
            let natural = zip(rows, sizes).reduce(0) { $0 + outlines[$1.0]!.height * $1.1 }
            // Keep natural letter spacing (tracking = 0); when a line is too tall to reach
            // both edges, scale it down and centre each row so left and right margins match.
            let scale = min(1, (box.height - gaps * tightest) / natural)
            let fillsWidth = scale >= 0.999
            let letters = natural * scale
            let gap = gaps == 0 ? 0 : min(max((box.height - letters) / gaps, tightest), loosest)
            var block = Block()
            var y: CGFloat = 0
            var widest: CGFloat = 0
            for (row, size) in zip(rows, sizes.map({ $0 * scale })) {
                let outline = outlines[row]!
                let width = outline.width * size
                let x = (box.width - width) / 2 - outline.minX * size
                block.rows.append(Row(words: row, fontSize: size, tracking: 0, x: x,
                                      baseline: y + outline.maxY * size, top: y, height: outline.height * size))
                widest = max(widest, width)
                y += outline.height * size + gap
            }
            block.size = CGSize(width: box.width, height: y - gap)
            // Wildly different sizes look like a mistake, not like emphasis.
            let contrast = sizes.max()! / sizes.min()!
            let evenness = contrast > 3.5 ? 0.6 : contrast > 2.6 ? 0.85 : 1
            let score = (fillsWidth ? 1 : 0) + (block.size.height / box.height) * (widest / box.width) * evenness
            if score > best.score { best = (score, block) }
        }
        func cut(from start: Int, _ rows: [Range<Int>]) {
            if start == units.count { place(rows); return }
            guard rows.count < maxRows else { return }
            for end in start..<units.count {
                cut(from: end + 1, rows + [units[start].lowerBound..<units[end].upperBound])
            }
        }
        cut(from: 0, [])
        return best.block
    }

    private static func length(_ range: Range<Int>, _ words: [String]) -> Int {
        words[range].reduce(0) { $0 + $1.count }
    }
}

/// A line set as a poster, filling word by word, each row coming into place with its own move.
struct PosterText: View {
    let words: [TimedWord]
    let clock: PlaybackClock
    let offset: Double
    let typeface: Typeface
    let palette: StagePalette
    let motion: StageMotion
    let box: CGSize

    @State private var isShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let words = typeface.isCaps ? words.map(\.uppercased) : words
        let block = PosterLayout.block(words.map(\.text), typeface: typeface, in: box)
        RowStack(block: block) {
            ForEach(Array(block.rows.enumerated()), id: \.offset) { index, row in
                KaraokeText(words: Array(words[row.words]), clock: clock, offset: offset,
                            ink: palette.ink.color, lit: palette.lit.color, upcomingOpacity: palette.upcoming, tracking: row.tracking)
                    .font(typeface.font(size: row.fontSize))
                    .lineLimit(1)
                    .fixedSize()
                    .modifier(RowMove(move: reduceMotion ? nil : motion.move(row: index), motion: motion,
                                      row: index, fontSize: row.fontSize, width: box.width, isShown: isShown))
            }
        }
        .onAppear { isShown = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(self.words.map(\.text).joined(separator: " "))
    }
}

/// The moves chosen on the Full Screen page, for one line.
struct StageMotion: Hashable {
    var moves: StageMoves = []
    var isMixed = true
    var strength = MoveStrength.medium
    /// Which line (or word) this is, so the moves take turns.
    var turn = 0
    /// Words come every few tenths of a second: half the way, in half the time.
    var isWord = false

    func move(row: Int) -> StageMoves? { moves.pick(line: turn, row: row, mixed: isMixed) }
    var amount: Double { strength.amount * (isWord ? 0.5 : 1) }
    var duration: Double { isWord ? 0.2 : strength.duration }
}

/// One row's way in. It starts at once and covers most of the distance in the first tenth
/// of a second, so the first word can be read when it's sung. The way out is a cut.
private struct RowMove: ViewModifier {
    let move: StageMoves?
    let motion: StageMotion
    let row: Int
    let fontSize: CGFloat
    let width: CGFloat
    let isShown: Bool

    func body(content: Content) -> some View {
        let away = move != nil && !isShown
        let delay = Double(row) * 0.04
        let side = width * 0.35 * motion.amount
        let x: CGFloat = !away ? 0 : move == .left ? -side : move == .right ? side : 0
        let y: CGFloat = !away ? 0 : move == .below ? fontSize * motion.amount : move == .above ? -fontSize * motion.amount : 0
        content
            .opacity(away ? 0 : 1)
            .animation(.easeOut(duration: 0.1).delay(delay), value: isShown)
            .scaleEffect(away && move == .zoom ? 1 - 0.35 * motion.amount : 1)
            .offset(x: x, y: y)
            .clipShape(RowClip(isOpen: !(away && (move == .below || move == .above))))
            .animation(move == nil ? nil : .timingCurve(0.16, 1, 0.3, 1, duration: motion.duration).delay(delay), value: isShown)
    }
}

/// Puts each row's baseline exactly where PosterLayout wants it.
private struct RowStack: Layout {
    let block: PosterLayout.Block

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { block.size }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, row) in zip(subviews, block.rows) {
            let baseline = view.dimensions(in: .unspecified)[VerticalAlignment.firstTextBaseline]
            view.place(at: CGPoint(x: bounds.minX + row.x, y: bounds.minY + row.baseline - baseline),
                       proposal: .unspecified)
        }
    }
}

/// Hides a row outside its own line while it rises or drops; open afterwards, so nothing is cut off.
private nonisolated struct RowClip: Shape {
    var isOpen: Bool
    func path(in rect: CGRect) -> Path {
        Path(isOpen ? rect.insetBy(dx: -rect.height, dy: -rect.height) : rect.insetBy(dx: -rect.height, dy: 0))
    }
}

private extension TimedWord {
    var uppercased: TimedWord {
        var word = self
        word.text = text.uppercased()
        word.parts = parts.map { .init(text: $0.text.uppercased(), start: $0.start, end: $0.end) }
        return word
    }
}

extension TimedWord {
    /// Words that aren't sung (a title): always fully lit.
    static func still(_ text: String) -> [TimedWord] {
        text.split(whereSeparator: \.isWhitespace).map {
            TimedWord(text: String($0), start: -1, end: -0.5, parts: [.init(text: String($0), start: -1, end: -0.5)], isEstimated: false)
        }
    }
}
