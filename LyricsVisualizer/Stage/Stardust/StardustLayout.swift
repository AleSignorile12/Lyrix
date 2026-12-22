import SwiftUI

/// Stardust: each word drawn in a few thousand short strokes, like chalk or crayon, that fly
/// into place and keep boiling a little, as drawings on paper do. Some words turn into a
/// picture (a heart, the sun); between lines the strokes gather into a spinning record.
/// Inspired by hand-drawn particle lyric videos (reference sent by the user, 17 Dec).
struct StardustLayout: View {
    /// The line being sung (nil before the first one).
    let line: WordLine?
    /// The line after it: its first word can form before the line itself takes over, and
    /// it tells a breath from a break.
    let next: WordLine?
    let clock: PlaybackClock
    let offset: Double
    let typeface: Typeface
    let palette: StagePalette
    /// Flecks in the words and the record's label.
    let accent: Color
    let box: CGSize
    let showsLine: Bool
    let showsPictures: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var field = StardustField()

    var body: some View {
        VStack(spacing: box.height * 0.04) {
            TimelineView(StardustSchedule(pace: field.pace, isPaused: !clock.isRunning)) { timeline in
                Canvas { context, size in
                    field.draw(in: &context, size: size, now: timeline.date.timeIntervalSinceReferenceDate,
                               song: clock.position() + offset, scene: scene,
                               instant: reduceMotion || !clock.isRunning, still: reduceMotion)
                }
            }
            .frame(width: box.width, height: showsLine ? box.height * 0.8 : box.height)
            if showsLine, let line, !line.words.isEmpty {
                KaraokeText(words: line.words, clock: clock, offset: offset, ink: palette.ink.color,
                            lit: palette.lit.color, upcomingOpacity: palette.upcoming)
                    .font(typeface.font(size: box.height * 0.055))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
        }
        .frame(width: box.width, height: box.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line?.words.map(\.text).joined(separator: " ") ?? "")
    }

    private var scene: StardustField.Scene {
        StardustField.Scene(line: line, next: next, font: typeface.nsFont(size: 100),
                            ink: palette.ink.color, dim: palette.ink.color.opacity(max(palette.upcoming, 0.55)),
                            accent: accent, isDark: palette.isDark, showsPictures: showsPictures)
    }
}

/// The Stardust layout's tile in the picker: a word in strokes, standing still.
struct StardustStill: View {
    let text: String
    let typeface: Typeface

    var body: some View {
        Canvas { context, size in
            guard let shape = StardustShapes.word(text, font: typeface.nsFont(size: 100), in: size, count: 320) else { return }
            var path = Path()
            var rng = SplitMix(state: 9)
            let length = Float(size.height) * 0.07
            for sample in shape.samples {
                let angle = Float.random(in: -.pi ... .pi, using: &rng)
                let half = SIMD2(cos(angle), sin(angle)) * length / 2
                path.move(to: CGPoint(x: CGFloat(sample.point.x - half.x), y: CGFloat(sample.point.y - half.y)))
                path.addLine(to: CGPoint(x: CGFloat(sample.point.x + half.x), y: CGFloat(sample.point.y + half.y)))
            }
            context.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: size.height * 0.025, lineCap: .round))
        }
    }
}

/// Until when the strokes are in flight (seconds since the reference date).
final class StardustPace: @unchecked Sendable {  // written and read on the main thread only
    var movingUntil = 0.0
}

/// 60 frames a second while strokes fly, 30 while they rest (the hand-drawn wobble changes only
/// ten times a second anyway): about half the drawing for the same look.
struct StardustSchedule: TimelineSchedule {
    let pace: StardustPace
    let isPaused: Bool

    func entries(from start: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        var next: Date? = start
        let pace = pace, isPaused = isPaused
        return AnyIterator {
            guard let date = next else { return nil }
            if isPaused { next = nil; return date }
            let moving = date.timeIntervalSinceReferenceDate < pace.movingUntil
            next = date.addingTimeInterval(moving ? 1.0 / 60 : 1.0 / 30)
            return date
        }
    }
}
