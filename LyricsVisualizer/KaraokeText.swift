import AppKit
import QuartzCore
import SwiftUI

/// A line drawn word by word: upcoming words dim, the word being sung fills left to
/// right, sung words stay lit (brief §5, word states).
///
/// The line is drawn once into two images, dim and lit. Core Animation then moves a
/// mask across each word on its own schedule, so the app does no work between line
/// changes. (Redrawing with SwiftUI every frame cost 9–34% CPU, measured 11 Dec.)
struct KaraokeText: View {
    let words: [TimedWord]
    let clock: PlaybackClock
    /// Song offset + global offset, in seconds (positive = earlier).
    let offset: Double
    var ink = Color.white
    /// Sung words; nil = the ink itself.
    var lit: Color?
    var upcomingOpacity = KaraokeStyle.upcoming
    /// A dark line around the letters, in points, for text over anything.
    var outline: CGFloat = 0
    /// Extra space between letters, in points.
    var tracking: CGFloat = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        // A hidden plain Text does the sizing (fast, cached by SwiftUI); the animated
        // layer sits exactly on top of it and draws at that size.
        Text(verbatim: words.map(\.text).joined(separator: " "))
            .tracking(tracking)
            .hidden()
            .overlay {
                KaraokeLayer(
                    look: .init(words: words, ink: ink, lit: lit ?? ink,
                                upcoming: contrast == .increased ? max(KaraokeStyle.upcomingIncreased, upcomingOpacity) : upcomingOpacity,
                                outline: outline, tracking: tracking),
                    timing: .init(anchor: clock.anchor, offset: offset + WordTiming.leadIn, reduceMotion: reduceMotion))
            }
            .accessibilityElement()
            .accessibilityLabel(words.map(\.text).joined(separator: " "))
    }
}

/// Opacities of the word states, tested for contrast in KaraokeStyleTests.
nonisolated enum KaraokeStyle {
    /// Upcoming words: brief says 30–38%. 0.4 keeps 3:1 (large text) on the stage black.
    static let upcoming = 0.4
    static let upcomingIncreased = 0.7
    /// The desktop: anything can be behind it, so everything is stronger than on the stage.
    static let overlayUpcoming = 0.52
    static let context = 0.65
    static let contextIncreased = 0.85
}

/// Marks which word a run of text belongs to.
private struct WordIndex: TextAttribute {
    let index: Int
}

/// What the line looks like: changing it redraws the images.
private struct Look: Hashable {
    var words: [TimedWord]
    var ink: Color
    var lit: Color
    var upcoming: Double
    var outline: CGFloat
    var tracking: CGFloat

    /// Only the text is drawn: new word times (following the voice) need no redraw.
    func looksLike(_ other: Look) -> Bool {
        ink == other.ink && lit == other.lit && upcoming == other.upcoming && outline == other.outline
            && tracking == other.tracking
            && words.map(\.text) == other.words.map(\.text)
    }
}

/// When the words are due: changing it only reschedules the animations.
private struct Timing: Hashable {
    var anchor: PlaybackClock.Anchor
    var offset: Double
    var reduceMotion: Bool

    /// Song time now, on the same clock the anchor uses.
    func songTime(at now: ContinuousClock.Instant = .now) -> Double {
        (anchor.isRunning ? anchor.position + (now - anchor.time).seconds : anchor.position) + offset
    }
}

private struct KaraokeLayer: NSViewRepresentable {
    let look: Look
    let timing: Timing

    func makeNSView(context: Context) -> KaraokeView { KaraokeView() }

    func updateNSView(_ view: KaraokeView, context: Context) {
        view.update(look: look, style: TextStyle(context.environment), timing: timing)
    }
}

/// The parts of the environment that change how the text is laid out.
private struct TextStyle: Hashable {
    var font: Font?
    var alignment: TextAlignment
    var lineLimit: Int?
    var minimumScaleFactor: CGFloat
    var colorScheme: ColorScheme
    var scale: CGFloat

    init(_ environment: EnvironmentValues) {
        font = environment.font
        alignment = environment.multilineTextAlignment
        lineLimit = environment.lineLimit
        minimumScaleFactor = environment.minimumScaleFactor
        colorScheme = environment.colorScheme
        scale = environment.displayScale
    }
}

/// One drawn line: the two images and where each word ended up.
private struct Drawing {
    var dim: CGImage?
    var lit: CGImage?
    var textSize: CGSize
    /// Room around the text for letters that reach out of their box, in points.
    var pad: CGFloat
    /// Per word, its rectangles (more than one if it wraps onto two runs), in text coordinates.
    var wordRects: [Int: [CGRect]]
}

private final class KaraokeView: NSView {
    private let dimLayer = CALayer()
    private let litLayer = CALayer()
    private let maskLayer = CALayer()
    private var look: Look?
    private var style: TextStyle?
    private var timing: Timing?
    private var current: Drawing?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        for sublayer in [dimLayer, litLayer] {
            sublayer.contentsGravity = .resize
            layer?.addSublayer(sublayer)
        }
        litLayer.mask = maskLayer
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }  // same top-left origin as the text layout

    /// Size and look the current images were drawn for.
    private var drawnFor: (size: CGSize, look: Look, style: TextStyle)?

    func update(look: Look, style: TextStyle, timing: Timing) {
        let restyled = self.look.map { !look.looksLike($0) } ?? true || style != self.style
        let retimed = look.words != self.look?.words || timing != self.timing
        self.look = look
        self.style = style
        if restyled {
            needsLayout = true  // redraw at the current size in layout()
        } else if retimed {
            self.timing = timing
            schedule()
        }
        self.timing = timing
    }

    /// Redraws only when the line, its style or its size changed.
    override func layout() {
        super.layout()
        guard let look, let style, bounds.width > 0 else { return }
        if drawnFor?.size != bounds.size || !(drawnFor?.look.looksLike(look) ?? false) || drawnFor?.style != style {
            drawnFor = (bounds.size, look, style)
            show(Self.draw(look: look, style: style, width: bounds.width))
            schedule()
        }
        placeLayers()
    }

    private func show(_ drawing: Drawing) {
        current = drawing
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dimLayer.contents = drawing.dim
        litLayer.contents = drawing.lit
        let scale = style?.scale ?? 2
        dimLayer.contentsScale = scale
        litLayer.contentsScale = scale
        CATransaction.commit()
    }

    private func placeLayers() {
        guard let current else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let frame = CGRect(x: -current.pad, y: -current.pad,
                           width: current.textSize.width + 2 * current.pad,
                           height: current.textSize.height + 2 * current.pad)
        // Line the drawn text up with the hidden Text it covers (same alignment).
        let spare = bounds.width - current.textSize.width
        let dx = switch style?.alignment {
        case .center: spare / 2
        case .trailing: spare
        default: 0.0
        }
        let dy = max(0, (bounds.height - current.textSize.height) / 2)
        dimLayer.frame = frame.offsetBy(dx: max(0, dx), dy: dy)
        litLayer.frame = dimLayer.frame
        maskLayer.frame = CGRect(origin: .zero, size: frame.size)
        CATransaction.commit()
    }

    /// One mask strip per word (and a soft edge riding on its end), each animated from
    /// the word's start to its end. Before its start a word is dim; after its end, lit.
    private func schedule() {
        guard let current, let look, let timing else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        maskLayer.sublayers = nil
        let songNow = timing.songTime()
        let mediaNow = CACurrentMediaTime()
        let pad = current.pad
        let rows = current.wordRects.values.joined()
        let top = rows.map(\.minY).min() ?? 0, bottom = rows.map(\.maxY).max() ?? 0
        for (index, word) in look.words.enumerated() {
            for rect in current.wordRects[index] ?? [] {
                let edge = max(rect.height * 0.25, 4)  // soft edge, ~8% of an average word
                let slop = rect.height * 0.08  // letters that lean out of their box
                let full = rect.width + 2 * slop + edge
                // Room above the first row and below the last only: between rows it lit the
                // tops of the words underneath (14 Dec).
                let y = rect.minY < top + 1 ? 0 : rect.minY + pad
                let height = (rect.maxY > bottom - 1 ? rect.maxY + 2 * pad : rect.maxY + pad) - y
                // Clipped to its own word: on big type the soft edge reached into the next
                // one, and showed on words not sung yet (14 Dec).
                let strip = CALayer()
                strip.masksToBounds = true
                strip.frame = CGRect(x: rect.minX + pad - slop, y: y, width: rect.width + 2 * slop, height: height)
                maskLayer.addSublayer(strip)
                let solid = CALayer()
                solid.backgroundColor = NSColor.black.cgColor
                solid.anchorPoint = CGPoint(x: 0, y: 0)
                solid.position = CGPoint(x: -edge, y: 0)
                let soft = CAGradientLayer()
                soft.colors = [NSColor.black.cgColor, NSColor.clear.cgColor]
                soft.startPoint = CGPoint(x: 0, y: 0.5)
                soft.endPoint = CGPoint(x: 1, y: 0.5)
                soft.anchorPoint = CGPoint(x: 0, y: 0)
                soft.bounds = CGRect(x: 0, y: 0, width: edge, height: height)
                strip.addSublayer(solid)
                strip.addSublayer(soft)

                let fill = timing.reduceMotion ? (word.start <= songNow ? 1 : 0) : word.fill(at: songNow)
                func place(_ amount: Double) {
                    solid.bounds = CGRect(x: 0, y: 0, width: full * amount, height: height)
                    soft.position = CGPoint(x: solid.position.x + full * amount, y: 0)
                }
                // Paused, or nothing left to animate: show the state as it is now.
                guard timing.anchor.isRunning, fill < 1 else { place(fill); continue }
                place(1)  // the model value: lit once its animation is over

                // Keyframes at syllable boundaries (one part = linear across the word).
                var values: [Double] = [0]
                var times: [Double] = [0]
                if timing.reduceMotion {
                    values = [0, 1]; times = [0, 0.001]
                } else {
                    let letters = Double(max(word.parts.reduce(0) { $0 + $1.text.count }, 1))
                    var done = 0.0
                    for part in word.parts {
                        done += Double(part.text.count)
                        values.append(done / letters)
                        times.append((part.end - word.start) / max(word.duration, 0.001))
                    }
                }
                let duration = timing.reduceMotion ? 0.001 : max(word.duration, 0.001)
                let begin = mediaNow + (word.start - songNow)
                let widths = CAKeyframeAnimation(keyPath: "bounds.size.width")
                widths.values = values.map { full * $0 }
                widths.keyTimes = times.map { NSNumber(value: min(max($0, 0), 1)) }
                let positions = CAKeyframeAnimation(keyPath: "position.x")
                positions.values = values.map { solid.position.x + full * $0 }
                positions.keyTimes = widths.keyTimes
                for (layer, animation) in [(solid, widths), (soft, positions)] {
                    animation.beginTime = begin
                    animation.duration = duration
                    animation.calculationMode = .linear
                    animation.fillMode = .backwards  // dim until the word starts
                    layer.add(animation, forKey: "fill")
                }
            }
        }
        CATransaction.commit()
    }

    /// Renders the dim and lit images with SwiftUI, recording where each word lands.
    private static func draw(look: Look, style: TextStyle, width: CGFloat?) -> Drawing {
        let pad: CGFloat = 8
        let recorder = WordRecorder()
        func image(lit: Bool) -> (CGImage?, CGSize) {
            let content = LineContent(look: look, style: style, lit: lit, recorder: lit ? nil : recorder)
                .padding(pad)
            let renderer = ImageRenderer(content: content)
            renderer.scale = style.scale
            renderer.isOpaque = false
            renderer.proposedSize = ProposedViewSize(width: width.map { $0 + 2 * pad }, height: nil)
            let image = renderer.cgImage
            let size = image.map { CGSize(width: CGFloat($0.width) / style.scale, height: CGFloat($0.height) / style.scale) } ?? .zero
            return (image, size)
        }
        let (dim, size) = image(lit: false)
        let (lit, _) = image(lit: true)
        // Merge runs of one word on the same line into one rectangle.
        var rects: [Int: [CGRect]] = [:]
        for (index, runs) in recorder.rects {
            var merged: [CGRect] = []
            for run in runs {
                if let last = merged.indices.last, abs(merged[last].midY - run.midY) < 1 {
                    merged[last] = merged[last].union(run)
                } else {
                    merged.append(run)
                }
            }
            rects[index] = merged
        }
        return Drawing(dim: dim, lit: lit,
                       textSize: CGSize(width: max(size.width - 2 * pad, 0), height: max(size.height - 2 * pad, 0)),
                       pad: pad, wordRects: rects)
    }
}

/// Where each word was drawn (filled in while rendering the dim image).
private final class WordRecorder {
    var rects: [Int: [CGRect]] = [:]
}

/// The line as SwiftUI text, all dim or all lit.
private struct LineContent: View {
    let look: Look
    let style: TextStyle
    let lit: Bool
    let recorder: WordRecorder?

    var body: some View {
        text
            .tracking(look.tracking)
            .font(style.font)
            .multilineTextAlignment(style.alignment)
            .lineLimit(style.lineLimit)
            .minimumScaleFactor(style.minimumScaleFactor)
            .foregroundStyle(lit ? look.lit : look.ink)
            .environment(\.colorScheme, style.colorScheme)
            .textRenderer(StaticRenderer(opacity: lit ? 1 : look.upcoming, outline: lit ? 0 : look.outline,
                                         recorder: recorder))
    }

    private var text: Text {
        look.words.indices.reduce(Text(verbatim: "")) { line, index in
            let word = Text(verbatim: look.words[index].text).customAttribute(WordIndex(index: index))
            return index == 0 ? word : Text("\(line) \(word)")
        }
    }
}

struct StaticRenderer: TextRenderer {
    let opacity: Double
    var outline: CGFloat = 0
    fileprivate var recorder: WordRecorder?

    init(opacity: Double, outline: CGFloat = 0) {
        self.opacity = opacity
        self.outline = outline
    }

    fileprivate init(opacity: Double, outline: CGFloat, recorder: WordRecorder?) {
        self.init(opacity: opacity, outline: outline)
        self.recorder = recorder
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        if outline > 0 {  // the letters in black all around, under the real ones
            for step in 0..<12 {
                var edge = context
                edge.addFilter(.colorMultiply(.black))
                let angle = Double(step) / 12 * 2 * .pi
                edge.translateBy(x: cos(angle) * outline, y: sin(angle) * outline)
                for run in layout.flatMap({ $0 }) { edge.draw(run) }
            }
        }
        context.opacity = opacity
        // The layout sits inset in this context (about a fifth of the type size), but the
        // image puts the text at its frame's corner. The widest line starts at the frame's
        // left edge and the first line at its top: measuring from there puts each word's
        // mask exactly on its letters. Without it the masks sat to the right, leaving a dim
        // sliver at the start of every word (17 Dec).
        let origin = CGPoint(x: layout.map { $0.typographicBounds.rect.minX }.min() ?? 0,
                             y: layout.first?.typographicBounds.rect.minY ?? 0)
        for run in layout.flatMap({ $0 }) {
            if let index = run[WordIndex.self]?.index {
                recorder?.rects[index, default: []].append(run.typographicBounds.rect.offsetBy(dx: -origin.x, dy: -origin.y))
            }
            context.draw(run)
        }
    }
}
