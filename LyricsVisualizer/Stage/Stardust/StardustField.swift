import AppKit
import simd
import SwiftUI

/// The strokes and where they're headed. Lives across frames (a reference, not state that
/// redraws the view): each frame only asks it to draw.
final class StardustField {
    /// Read by the redraw schedule: smooth while strokes fly, half the frames while they rest.
    let pace = StardustPace()
    struct Scene {
        var line: WordLine?
        var next: WordLine?
        var font: NSFont
        var ink: Color
        var dim: Color
        var accent: Color
        var isDark: Bool
        var showsPictures: Bool
    }

    private struct Particle {
        var from = SIMD2<Float>.zero
        var delay: Float = 0
        var duration: Float = 0
        var curve: Float = 0
        let seed: UInt64
        let length: Float
        let isFleck: Bool
        let restAngle: Float
    }

    private var particles: [Particle] = []
    private var shape = StardustShape(samples: [], spins: false)
    private var key = ""
    private var size = CGSize.zero
    private var changedAt = 0.0
    /// Reduce Motion: pictures hold still.
    private var isStill = false
    private var beat: TimedWord?
    /// The last word drawn, held through blank lines until a real break.
    private var lastWord: TimedWord?
    private var pictureColor = Color.white
    private var cache: [String: StardustShape] = [:]

    /// Turns per second of the record, in radians: slow enough to read as a record, not a fan.
    private static let spin = 1.1
    /// How early a word starts forming: about one flight, so it lands as it's sung.
    private static let ahead = 0.12

    /// Whether every stroke is where it belongs, none in flight.
    var isInPlace: Bool { !key.isEmpty && particles.allSatisfy { $0.duration == 0 } }

    /// Heads the strokes for what's sung now. At a new size (the window opening, resized or
    /// going full screen) they're put in place at once: flying in from all over, they'd stay
    /// spread across the stage for as long as macOS animates the window.
    func prepare(size: CGSize, now: Double, song: Double, scene: Scene, instant: Bool, still: Bool) {
        isStill = still
        if size != self.size { reset(size: size) }
        let (key, beat, picture, onScreen) = target(song: song, scene: scene)
        if key != self.key, let shape = makeShape(key: key, beat: beat, picture: picture, scene: scene) {
            // Always a short morph (never a jump, which reads as a glitch), never more than about
            // a third of the time the word is on screen.
            let flight = instant || self.key.isEmpty ? 0 : min(0.2, max(0.08, onScreen * 0.35))
            retarget(to: shape, now: now, flight: Float(flight), gathersLeftToRight: beat != nil && picture == nil)
            self.key = key
            self.beat = picture == nil ? beat : nil
            if let picture { pictureColor = scene.isDark ? picture.color : scene.ink }
        }
    }

    func draw(in context: inout GraphicsContext, size: CGSize, now: Double, song: Double, scene: Scene,
              instant: Bool, still: Bool) {
        guard size.width > 10, size.height > 10 else { return }
        prepare(size: size, now: now, song: song, scene: scene, instant: instant, still: still)
        guard !key.isEmpty else { return }  // nothing to form yet: never show loose strokes
        let fill = Float(self.beat?.fill(at: song + WordTiming.leadIn) ?? 1)
        let spin = still ? 0 : Float((now * Self.spin).truncatingRemainder(dividingBy: 2 * .pi))
        let base = max(Float(size.height) * 0.009, 2.4)
        let frame = UInt64(max(0, now * 10))  // the boil: a new hand-drawn wobble ten times a second
        var lit = Path(), dim = Path(), accent = Path(), drawn = Path()
        for i in particles.indices {
            let particle = particles[i]
            let sample = shape.samples[i]
            let (point, velocity, progress) = position(i, now: now, spin: spin)
            // Strokes while flying; once landed, close to dots, so the letters read as filled
            // shapes (the record keeps its strokes: they draw the grooves).
            let landed = shape.spins ? 0 : max(0, min(1, (progress - 0.6) / 0.4))
            var length = base * particle.length * (1 - 0.7 * landed)
            var angle = (sample.angle ?? particle.restAngle) + (shape.spins ? spin : 0)
            let speed = simd_length(velocity)
            if speed > base * 8 {
                angle = atan2(velocity.y, velocity.x)
                length += min(speed * 0.008, base * 1.5)
            }
            var center = point
            if !still {
                let a = StardustShapes.unit(particle.seed, frame), b = StardustShapes.unit(particle.seed &+ 1, frame)
                center += SIMD2(a - 0.5, b - 0.5) * base * 0.2  // a gentle boil: the shape stays put
                angle += (a - b) * 0.25
            }
            let half = SIMD2(cos(angle), sin(angle)) * length / 2
            let start = CGPoint(x: CGFloat(center.x - half.x), y: CGFloat(center.y - half.y))
            let end = CGPoint(x: CGFloat(center.x + half.x), y: CGFloat(center.y + half.y))
            switch (sample.tint, particle.isFleck) {
            case (.picture, false): drawn.move(to: start); drawn.addLine(to: end)
            case (.accent, _), (.ink, true): accent.move(to: start); accent.addLine(to: end)
            default:
                if sample.along <= fill { lit.move(to: start); lit.addLine(to: end) }
                else { dim.move(to: start); dim.addLine(to: end) }
            }
        }
        // Never thinner than a pencil line.
        let style = StrokeStyle(lineWidth: max(CGFloat(base) * 1.05, 2.4), lineCap: .round)
        context.stroke(dim, with: .color(scene.dim), style: style)
        context.stroke(accent, with: .color(scene.accent), style: style)
        context.stroke(drawn, with: .color(pictureColor), style: style)
        context.stroke(lit, with: .color(scene.ink), style: style)
    }

    /// What the strokes should draw now: a word, its picture, or the record.
    /// What the strokes should draw now (a word, a picture in its place, or the record), and
    /// for how long it stays on screen.
    func target(song: Double, scene: Scene) -> (String, TimedWord?, StardustShapes.Picture?, Double) {
        let record = ("record", nil as TimedWord?, nil as StardustShapes.Picture?, Double.infinity)
        // This line's words and the next line's, so a new line's first word isn't late.
        var beats: [(word: TimedWord, id: String)] = []
        for line in [scene.line, scene.next].compactMap({ $0 }) where !line.words.isEmpty {
            // Quick little words travel together: time to read them.
            beats += WordTiming.beats(of: line, shortest: 0.4).enumerated().map { ($1, "\(line.start)/\($0)") }
        }
        // A word starts forming just before it's sung, so it's whole when the voice reaches it.
        guard let index = beats.lastIndex(where: { $0.word.start <= song + WordTiming.leadIn + Self.ahead }) else {
            // Between lines (a blank line in the lyrics, or the next line not started yet): keep
            // the last word until the pause turns into a real break.
            let comingStart = beats.first?.word.start ?? scene.next?.start
            if let held = lastWord, held.start <= song + 1,
               !Self.isBreak(song: song, wordEnd: held.end, nextStart: comingStart) {
                if !key.isEmpty { return (key, beat, nil, 0) }
                // The size changed meanwhile: draw it again.
                let picture = scene.showsPictures ? StardustShapes.picture(for: held.text) : nil
                return ("held \(held.text)", held, picture, 0)
            }
            return record  // before the first word, or a real break
        }
        let (word, id) = beats[index]
        lastWord = word
        let upcoming = index + 1 < beats.count ? beats[index + 1].word.start : nil
        if Self.isBreak(song: song, wordEnd: word.end, nextStart: upcoming) { return record }
        let onScreen = (upcoming ?? word.end + 1.5) - song
        // The picture takes the word's place from its first syllable (the line underneath keeps the text).
        if scene.showsPictures, let picture = StardustShapes.picture(for: word.text) {
            return ("p \(id) \(picture.symbol)", word, picture, onScreen)
        }
        return ("w \(id) \(word.text)", word, nil, onScreen)
    }

    /// The record only for a long instrumental break: a pause of 20 s or more, from 10 s after
    /// the last word until 2.5 s before the next. Shorter pauses keep the last word.
    static func isBreak(song: Double, wordEnd: Double, nextStart: Double?) -> Bool {
        guard song >= wordEnd + 10 else { return false }
        guard let nextStart else { return true }  // nothing more to sing
        return nextStart - wordEnd >= 20 && nextStart - song > 2.5
    }

    private func makeShape(key: String, beat: TimedWord?, picture: StardustShapes.Picture?,
                           scene: Scene) -> StardustShape? {
        let cacheKey = picture.map { "p \($0.symbol)" } ?? beat.map { "w \($0.text) \(scene.font.fontName)" } ?? "record"
        if let cached = cache[cacheKey] { return cached }
        let count = particles.count
        let made: StardustShape?
        if let picture {
            made = StardustShapes.picture(picture.symbol, in: size, count: count).map {
                var shape = $0
                shape.motion = StardustMotion.of(picture.symbol)
                return shape
            }
        } else if let beat {
            made = StardustShapes.word(beat.text.uppercased(), font: scene.font, in: size, count: count)
        } else {
            made = StardustShapes.record(in: size, count: count)
        }
        guard let made else { return nil }
        if cache.count > 80 { cache.removeAll() }
        cache[cacheKey] = made
        return made
    }

    private func reset(size: CGSize) {
        self.size = size
        cache.removeAll()
        key = ""
        let count = min(6500, max(3200, Int(size.width * size.height / 75)))
        var rng = SplitMix(state: 0x5747_4152)
        particles = (0..<count).map { i in
            Particle(from: SIMD2(Float.random(in: 0...Float(size.width), using: &rng),
                                 Float.random(in: 0...Float(size.height), using: &rng)),
                     seed: UInt64(i) &* 0x9E37_79B9 &+ 17,
                     length: Float.random(in: 0.5...1.2, using: &rng),
                     isFleck: Float.random(in: 0..<1, using: &rng) < 0.06,
                     restAngle: Float.random(in: -.pi ... .pi, using: &rng))
        }
        // Only until the first target, which they take at once (see `prepare`).
        shape = StardustShape(samples: particles.map { .init(point: $0.from, along: 0, angle: nil, tint: .ink) },
                              spins: false)
    }

    private func retarget(to new: StardustShape, now: Double, flight: Float, gathersLeftToRight: Bool) {
        let instant = flight == 0
        let spin = Float((now * Self.spin).truncatingRemainder(dividingBy: 2 * .pi))
        var rng = SplitMix(state: UInt64(bitPattern: Int64(now * 1000)))
        let froms = particles.indices.map { position($0, now: now, spin: spin).0 }
        // Left goes to left, top to top: one word morphs into the next instead of exploding.
        // Both sides are put in reading order (bands across, then along each band) and paired.
        let bands = Float(size.height) / 6
        func order(_ p: SIMD2<Float>) -> Float { (p.y / bands).rounded(.down) * 100_000 + p.x }
        let strokes = particles.indices.sorted { order(froms[$0]) < order(froms[$1]) }
        let places = new.samples.indices.sorted { order(new.samples[$0].point) < order(new.samples[$1].point) }
        var samples = new.samples
        for (stroke, place) in zip(strokes, places) { samples[stroke] = new.samples[place] }
        for i in particles.indices {
            particles[i].from = froms[i]
            let along = samples[i].along
            particles[i].delay = instant ? 0 : ((gathersLeftToRight ? along * 0.2 : 0) + Float.random(in: 0...0.1, using: &rng)) * flight
            particles[i].duration = instant ? 0 : flight * Float.random(in: 0.65...0.85, using: &rng)
            particles[i].curve = Float.random(in: -0.12...0.12, using: &rng)
        }
        shape = new
        shape.samples = samples
        changedAt = now
        pace.movingUntil = now + Double(flight) * 1.4 + 0.05
    }

    /// Where stroke `i` is, and how fast it's going (points per second).
    private func position(_ i: Int, now: Double, spin: Float) -> (SIMD2<Float>, SIMD2<Float>, Float) {
        let particle = particles[i]
        var to = shape.samples[i].point
        if shape.spins {
            let c = SIMD2(Float(size.width), Float(size.height)) / 2, d = to - c
            to = c + SIMD2(d.x * cos(spin) - d.y * sin(spin), d.x * sin(spin) + d.y * cos(spin))
        } else if shape.motion != .none, !isStill {
            to = shape.motion.apply(to, in: size, time: Float(now - changedAt), phase: StardustShapes.unit(particle.seed, 7))
        }
        guard particle.duration > 0 else { return (to, .zero, 1) }
        let t = min(max((Float(now - changedAt) - particle.delay) / particle.duration, 0), 1)
        let e = t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2  // ease in and out
        let rate = t < 0.5 ? 12 * t * t : 3 * pow(-2 * t + 2, 2) / 2  // its slope
        let d = to - particle.from
        let side = SIMD2(-d.y, d.x) * particle.curve
        let point = particle.from + d * e + side * sin(.pi * e)
        let velocity = t > 0 && t < 1 ? d * rate / particle.duration : .zero
        return (point, velocity, t)
    }
}
