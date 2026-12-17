import AppKit
import simd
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

    func draw(in context: inout GraphicsContext, size: CGSize, now: Double, song: Double, scene: Scene,
              instant: Bool, still: Bool) {
        guard size.width > 10, size.height > 10 else { return }
        isStill = still
        if size != self.size { reset(size: size) }
        let (key, beat, picture, onScreen) = target(song: song, scene: scene)
        if key != self.key, let shape = makeShape(key: key, beat: beat, picture: picture, scene: scene) {
            // Always a short morph (never a jump, which reads as a glitch), never more than about
            // a third of the time the word is on screen.
            let flight = instant ? 0 : min(0.2, max(0.08, onScreen * 0.35))
            retarget(to: shape, now: now, flight: Float(flight), gathersLeftToRight: beat != nil && picture == nil)
            self.key = key
            self.beat = picture == nil ? beat : nil
            if let picture { pictureColor = scene.isDark ? picture.color : scene.ink }
        }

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
                return (key, beat, nil, 0)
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
        // Until the first target: scattered where they are.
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

/// Where the strokes go: one sample per stroke.
struct StardustShape {
    struct Sample {
        var point: SIMD2<Float>
        /// Across the word, 0 at its left edge and 1 at its right: lit as the syllables are sung.
        var along: Float
        /// Fixed direction (the record's grooves); nil: the stroke's own.
        var angle: Float?
        var tint: Tint
    }

    enum Tint { case ink, accent, picture }

    var samples: [Sample]
    var spins: Bool
    /// How a picture keeps moving once drawn.
    var motion = StardustMotion.none
}

enum StardustShapes {
    struct Picture {
        var symbol: String
        var color: Color
    }

    private static let red = Color(red: 1, green: 0.36, blue: 0.5), orange = Color(red: 1, green: 0.6, blue: 0.25)
    private static let gold = Color(red: 1, green: 0.86, blue: 0.42), blue = Color(red: 0.5, green: 0.74, blue: 1)
    private static let green = Color(red: 0.5, green: 0.9, blue: 0.55), violet = Color(red: 0.78, green: 0.62, blue: 1)
    private static let cream = Color(red: 0.98, green: 0.93, blue: 0.82)

    /// Words drawn as a picture instead of letters (English and Italian), and the symbol for each.
    static let pictures: [(words: Set<String>, symbol: String, color: Color)] = [
        (["love", "loved", "loving", "lover", "lovers", "heart", "hearts", "amore", "amo", "cuore", "cuori", "innamorato", "innamorata"], "heart.fill", red),
        (["heartbreak", "heartbroken", "broken", "spezzato", "spezzata"], "heart.slash.fill", red),
        (["sun", "sunshine", "sunlight", "sunny", "sole"], "sun.max.fill", orange),
        (["morning", "sunrise", "dawn", "mattina", "alba"], "sunrise.fill", orange),
        (["sunset", "evening", "tramonto", "sera"], "sunset.fill", orange),
        (["moon", "luna"], "moon.fill", gold),
        (["night", "tonight", "midnight", "notte", "stanotte", "mezzanotte"], "moon.stars.fill", gold),
        (["star", "stars", "stella", "stelle"], "star.fill", gold),
        (["magic", "shine", "shining", "glow", "sparkle", "magia", "brilla", "brillare"], "sparkles", gold),
        (["forever", "infinity", "infinite", "eternity", "eternal", "always", "sempre", "infinito", "eterno", "eterna"], "infinity", red),
        (["fire", "flame", "flames", "burn", "burning", "fuoco", "fiamme", "brucia", "bruciare"], "flame.fill", orange),
        (["rain", "raining", "rainy", "pioggia", "piove"], "cloud.rain.fill", blue),
        (["cloud", "clouds", "sky", "skies", "nuvola", "nuvole", "cielo"], "cloud.fill", blue),
        (["snow", "cold", "winter", "frozen", "ice", "neve", "freddo", "inverno", "ghiaccio"], "snowflake", blue),
        (["storm", "tempesta"], "cloud.bolt.rain.fill", blue),
        (["lightning", "thunder", "electric", "fulmine", "tuono", "elettrico"], "bolt.fill", gold),
        (["rainbow", "arcobaleno"], "rainbow", violet),
        (["tears", "tear", "cry", "crying", "cried", "lacrime", "lacrima", "piango", "piangere"], "drop.fill", blue),
        (["sea", "ocean", "wave", "waves", "mare", "oceano", "onda", "onde"], "water.waves", blue),
        (["world", "earth", "planet", "mondo", "terra", "pianeta"], "globe.europe.africa.fill", blue),
        (["mountain", "mountains", "montagna", "montagne"], "mountain.2.fill", green),
        (["leaf", "leaves", "nature", "foglia", "foglie", "natura"], "leaf.fill", green),
        (["tree", "trees", "garden", "forest", "albero", "alberi", "giardino", "bosco", "foresta"], "tree.fill", green),
        (["flower", "flowers", "rose", "roses", "fiore", "fiori", "rosa", "rose"], "camera.macro", red),
        (["bird", "birds", "uccello", "uccelli"], "bird.fill", blue),
        (["dog", "cat", "cane", "gatto"], "pawprint.fill", cream),
        (["fly", "flying", "plane", "volare", "volo", "aereo"], "airplane", blue),
        (["car", "drive", "driving", "macchina", "guido", "guidare"], "car.fill", red),
        (["road", "highway", "strada", "autostrada"], "road.lanes", cream),
        (["run", "running", "runaway", "corro", "correre", "scappare"], "figure.run", green),
        (["dance", "dancing", "dancer", "ballo", "ballare", "balla", "balliamo"], "figure.dance", violet),
        (["together", "friend", "friends", "insieme", "amico", "amica", "amici"], "person.2.fill", cream),
        (["door", "doors", "porta"], "door.left.hand.closed", gold),
        (["home", "house", "casa"], "house.fill", gold),
        (["key", "keys", "chiave", "chiavi"], "key.fill", gold),
        (["lock", "locked", "chiuso", "chiusa"], "lock.fill", gold),
        (["bed", "sleep", "sleeping", "letto", "dormire", "dormo"], "bed.double.fill", violet),
        (["dream", "dreams", "dreaming", "sogno", "sogni", "sognare"], "moon.zzz.fill", violet),
        (["eyes", "eye", "occhi", "occhio"], "eye.fill", cream),
        (["smile", "smiling", "happy", "sorriso", "sorridi", "felice"], "face.smiling", gold),
        (["hello", "goodbye", "bye", "ciao", "addio"], "hand.wave.fill", cream),
        (["time", "clock", "hours", "tempo", "orologio"], "clock.fill", cream),
        (["phone", "call", "calling", "telefono", "chiamami", "chiamata"], "phone.fill", green),
        (["letter", "message", "lettera", "messaggio"], "envelope.fill", cream),
        (["music", "song", "songs", "melody", "musica", "canzone", "canzoni"], "music.note", violet),
        (["sing", "singing", "canto", "cantare", "canta"], "music.mic", violet),
        (["listen", "headphones", "ascolta", "ascolto", "ascoltare"], "headphones", violet),
        (["guitar", "chitarra"], "guitars.fill", orange),
        (["party", "festa"], "party.popper.fill", gold),
        (["gift", "present", "regalo"], "gift.fill", red),
        (["wine", "drink", "drinking", "drunk", "vino", "bere", "bevo"], "wineglass.fill", red),
        (["money", "cash", "rich", "soldi", "ricco"], "dollarsign.circle.fill", green),
        (["diamond", "diamonds", "diamante", "diamanti"], "diamond.fill", blue),
        (["king", "queen", "crown", "regina", "corona"], "crown.fill", gold),
        (["photo", "picture", "camera", "foto"], "camera.fill", cream),
        (["book", "story", "libro", "storia"], "book.fill", cream),
        (["game", "games", "gioco", "giochi"], "gamecontroller.fill", violet),
        (["hurt", "pain", "wound", "dolore", "ferita", "male"], "bandage.fill", red),
        (["kiss", "kisses", "lips", "bacio", "baci", "labbra"], "mouth.fill", red),
        (["hand", "hands", "mano", "mani"], "hand.raised.fill", cream),
        (["hug", "hugs", "abbraccio", "abbracci", "abbracciami"], "figure.2.arms.open", red),
        (["light", "lights", "idea", "luce", "luci"], "lightbulb.fill", gold),
        (["city", "town", "città", "citta"], "building.2.fill", cream),
        (["train", "treno"], "tram.fill", blue),
        (["bus", "autobus"], "bus.fill", gold),
        (["bike", "bicycle", "bici", "bicicletta"], "bicycle", green),
        (["boat", "ship", "sail", "barca", "nave"], "sailboat.fill", blue),
        (["beach", "summer", "spiaggia", "estate"], "beach.umbrella.fill", orange),
        (["umbrella", "ombrello"], "umbrella.fill", violet),
        (["wind", "vento"], "wind", blue),
        (["smoke", "fumo"], "smoke.fill", cream),
        (["coffee", "caffè", "caffe"], "cup.and.saucer.fill", orange),
        (["cake", "birthday", "torta", "compleanno"], "birthday.cake.fill", red),
        (["bell", "bells", "campana", "campane"], "bell.fill", gold),
        (["mind", "brain", "head", "mente", "testa", "cervello"], "brain.head.profile", violet),
        (["walk", "walking", "cammino", "camminare"], "figure.walk", green),
        (["swim", "swimming", "nuoto", "nuotare"], "figure.pool.swim", blue),
        (["football", "soccer", "calcio", "pallone"], "soccerball", cream),
        (["win", "winner", "winning", "trophy", "vincere", "vinco", "vittoria"], "trophy.fill", gold),
        (["boom", "bomb", "explode", "bomba", "esplode"], "burst.fill", orange),
        (["scream", "shout", "loud", "urlo", "urlare", "gridare"], "megaphone.fill", orange),
        (["radio"], "radio.fill", violet),
        (["tv", "television", "televisione"], "tv.fill", blue),
        (["glasses", "occhiali"], "eyeglasses", cream),
        (["flag", "bandiera"], "flag.fill", red),
        (["map", "mappa"], "map.fill", green),
        (["baby", "babies", "bambino", "bambina", "bimbo", "bimba"], "teddybear.fill", orange),
        (["heaven", "paradise", "paradiso"], "cloud.sun.fill", gold),
        (["dark", "darkness", "shadow", "shadows", "buio", "ombra", "ombre"], "moon.haze.fill", violet),
        (["energy", "power", "charge", "energia", "carica"], "battery.100.bolt", green),
        (["text", "texts", "chat", "sms"], "message.fill", green),
        (["movie", "movies", "film", "cinema"], "film.fill", cream),
        (["ticket", "tickets", "biglietto", "biglietti"], "ticket.fill", gold),
        (["shopping", "shop", "bag", "negozio", "borsa"], "bag.fill", red),
        (["luck", "lucky", "chance", "dice", "fortuna", "dadi"], "dice.fill", cream),
        (["hear", "ear", "ears", "sentire", "orecchio", "orecchie"], "ear.fill", cream),
        (["cut", "scissors", "forbici", "tagliare"], "scissors", blue),
        (["art", "paint", "painting", "colors", "colours", "arte", "dipingere", "colori"], "paintpalette.fill", orange),
        (["write", "writing", "wrote", "pen", "scrivere", "scrivo", "penna"], "pencil", gold),
        (["fish", "pesce", "pesci"], "fish.fill", blue),
        (["slow", "slowly", "lento", "lenta"], "tortoise.fill", green),
        (["fast", "faster", "hurry", "veloce", "corri"], "hare.fill", cream),
        (["wait", "waiting", "aspetto", "aspettare", "attesa"], "hourglass", gold),
        (["puzzle", "pieces", "pezzi"], "puzzlepiece.fill", violet),
        (["safe", "protect", "shield", "proteggere", "scudo"], "shield.fill", blue),
    ]

    /// The picture for a word, or for the first word of a few sung together.
    static func picture(for text: String) -> Picture? {
        for token in text.lowercased().split(whereSeparator: { !$0.isLetter }) {
            if let match = pictures.first(where: { $0.words.contains(String(token)) }) {
                return Picture(symbol: match.symbol, color: match.color)
            }
        }
        return nil
    }

    static func word(_ text: String, font: NSFont, in size: CGSize, count: Int) -> StardustShape? {
        func line(_ points: CGFloat) -> CTLine {
            let face = NSFont(descriptor: font.fontDescriptor, size: points) ?? font
            let attributes: [NSAttributedString.Key: Any] = [
                .font: face, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
            ]
            return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        }
        let probe = CTLineGetBoundsWithOptions(line(100), .useGlyphPathBounds)
        guard probe.width > 0, probe.height > 0 else { return nil }
        let scale = min(size.width * 0.9 / probe.width, size.height * 0.6 / probe.height)
        let fitted = line(100 * scale)
        let bounds = CTLineGetBoundsWithOptions(fitted, .useGlyphPathBounds)
        let position = CGPoint(x: (size.width - bounds.width) / 2 - bounds.minX,
                               y: (size.height - bounds.height) / 2 - bounds.minY)
        let shape = sample(in: size, count: count, seed: UInt64(truncatingIfNeeded: text.hashValue)) { context in
            context.setFillColor(.white)
            context.textPosition = position
            CTLineDraw(fitted, context)
        } tint: { _ in .ink }
        return shape
    }

    static func picture(_ symbol: String, in size: CGSize, count: Int) -> StardustShape? {
        let configuration = NSImage.SymbolConfiguration(pointSize: 160, weight: .heavy)
        guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) else { return nil }
        var rect = CGRect(origin: .zero, size: image.size)
        guard let cgImage = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        let side = min(size.width * 0.7, size.height * 0.72)  // room to beat and bounce
        let scale = side / max(rect.width, rect.height)
        let drawn = CGRect(x: (size.width - rect.width * scale) / 2, y: (size.height - rect.height * scale) / 2,
                           width: rect.width * scale, height: rect.height * scale)
        // The outline in ink, the inside in the picture's colour.
        return sample(in: size, count: count, seed: UInt64(truncatingIfNeeded: symbol.hashValue)) { context in
            context.draw(cgImage, in: drawn)
        } tint: { isEdge in isEdge ? .ink : .picture }
    }

    /// Grooves turning around a label in the album colour.
    static func record(in size: CGSize, count: Int) -> StardustShape {
        var rng = SplitMix(state: 33)
        let center = SIMD2(Float(size.width), Float(size.height)) / 2
        let radius = Float(min(size.width, size.height)) * 0.46
        let samples = (0..<count).map { _ -> StardustShape.Sample in
            let isLabel = Float.random(in: 0..<1, using: &rng) < 0.16
            let ring = isLabel ? Float.random(in: 0.03...0.3, using: &rng)
                : 0.36 + Float(Int.random(in: 0..<9, using: &rng)) * 0.08 + Float.random(in: -0.012...0.012, using: &rng)
            let angle = Float.random(in: -.pi ... .pi, using: &rng)
            let point = center + SIMD2(cos(angle), sin(angle)) * ring * radius
            return .init(point: point, along: 0, angle: isLabel ? nil : angle + .pi / 2, tint: isLabel ? .accent : .ink)
        }
        return StardustShape(samples: samples, spins: true)
    }

    /// Draws a mask small, then picks `count` points inside it.
    private static func sample(in size: CGSize, count: Int, seed: UInt64, draw: (CGContext) -> Void,
                               tint: (Bool) -> StardustShape.Tint) -> StardustShape? {
        let scale = min(1, 420 / size.width)
        let width = max(Int(size.width * scale), 8), height = max(Int(size.height * scale), 8)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        context.scaleBy(x: CGFloat(width) / size.width, y: CGFloat(height) / size.height)
        draw(context)
        let alpha = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        func filled(_ x: Int, _ y: Int) -> Bool {
            x >= 0 && y >= 0 && x < width && y < height && alpha[(y * width + x) * 4 + 3] > 140
        }
        var inside: [(x: Int, y: Int)] = []
        var minX = width, maxX = 0
        for y in 0..<height { for x in 0..<width where filled(x, y) {  // row 0 is the top
            inside.append((x, y)); minX = min(minX, x); maxX = max(maxX, x)
        } }
        guard !inside.isEmpty else { return nil }
        var rng = SplitMix(state: seed)
        let step = SIMD2(Float(size.width) / Float(width), Float(size.height) / Float(height))
        let span = Float(max(maxX - minX + 1, 1))
        // Spread evenly: one point in each cell of a jittered grid sized to the shape, so the
        // letters fill without the holes and clumps of picking at random.
        let cell = max(sqrt(Float(inside.count) / Float(count)), 0.5)
        var points: [SIMD2<Float>] = []
        var y: Float = 0
        while y < Float(height) {
            var x: Float = 0
            while x < Float(width) {
                let p = SIMD2(x + Float.random(in: 0..<cell, using: &rng), y + Float.random(in: 0..<cell, using: &rng))
                if filled(Int(p.x), Int(p.y)) { points.append(p) }
                x += cell
            }
            y += cell
        }
        points.shuffle(using: &rng)
        while points.count < count {  // thin shapes: top up anywhere inside
            let pixel = inside[Int.random(in: 0..<inside.count, using: &rng)]
            points.append(SIMD2(Float(pixel.x) + Float.random(in: 0..<1, using: &rng),
                                Float(pixel.y) + Float.random(in: 0..<1, using: &rng)))
        }
        let samples = points.prefix(count).map { p -> StardustShape.Sample in
            let x = Int(p.x), y = Int(p.y)
            let isEdge = !(filled(x - 2, y) && filled(x + 2, y) && filled(x, y - 2) && filled(x, y + 2))
            return .init(point: p * step, along: (p.x - Float(minX)) / span, angle: nil, tint: tint(isEdge))
        }
        return StardustShape(samples: samples, spins: false)
    }

    /// A steady random number in 0..<1 for a stroke and a moment.
    static func unit(_ a: UInt64, _ b: UInt64) -> Float {
        var rng = SplitMix(state: a &* 0x9E37_79B9_7F4A_7C15 ^ b &* 0xBF58_476D_1CE4_E5B9)
        return Float(rng.next() >> 40) / 16_777_216
    }
}

/// Small, fast, and the same every run for the same seed.
struct SplitMix: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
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

/// Each picture keeps moving in its own way once drawn: the heart beats, the sun turns, the
/// sea rolls. Moves the strokes' targets, so the strokes keep their hand-drawn wobble on top.
enum StardustMotion: Equatable {
    case none, beat, turn, rock, sway, flicker, roll, bounce, drift, twinkle, fall, drip, breathe

    static func of(_ symbol: String) -> StardustMotion {
        switch symbol {
        case "heart.fill", "heart.slash.fill": .beat
        case "sun.max.fill": .turn
        case "moon.fill", "moon.stars.fill", "moon.zzz.fill", "bed.double.fill", "hand.wave.fill", "key.fill", "lock.fill",
             "globe.europe.africa.fill", "clock.fill": .rock
        case "figure.dance", "leaf.fill", "camera.macro", "person.2.fill", "wineglass.fill", "guitars.fill", "music.mic": .sway
        case "flame.fill": .flicker
        case "water.waves", "road.lanes", "rainbow": .roll
        case "music.note", "party.popper.fill", "gift.fill", "headphones", "figure.run", "pawprint.fill",
             "gamecontroller.fill", "face.smiling", "dollarsign.circle.fill": .bounce
        case "airplane", "car.fill", "bird.fill", "cloud.fill", "envelope.fill", "phone.fill", "crown.fill": .drift
        case "star.fill", "sparkles", "bolt.fill", "snowflake", "diamond.fill": .twinkle
        case "cloud.rain.fill", "cloud.bolt.rain.fill": .fall
        case "drop.fill": .drip
        case "lightbulb.fill", "trophy.fill", "burst.fill": .twinkle
        case "tram.fill", "bus.fill", "bicycle", "sailboat.fill": .drift
        case "beach.umbrella.fill", "flag.fill", "figure.2.arms.open", "smoke.fill": .sway
        case "umbrella.fill", "bell.fill", "hand.raised.fill", "eyeglasses": .rock
        case "wind", "figure.pool.swim": .roll
        case "birthday.cake.fill", "figure.walk", "soccerball", "radio.fill": .bounce
        case "mouth.fill", "megaphone.fill", "ear.fill": .beat
        case "dice.fill": .turn
        case "teddybear.fill", "tree.fill", "pencil": .sway
        case "cloud.sun.fill", "tortoise.fill": .drift
        case "moon.haze.fill", "ticket.fill", "scissors", "paintpalette.fill", "hourglass": .rock
        case "battery.100.bolt": .twinkle
        case "message.fill", "bag.fill", "hare.fill": .bounce
        case "fish.fill": .roll
        default: .breathe
        }
    }

    /// Where a target point is `time` seconds after the picture was drawn. `phase` is the
    /// stroke's own number in 0..<1, for moves where each stroke goes its own way.
    func apply(_ point: SIMD2<Float>, in size: CGSize, time t: Float, phase: Float) -> SIMD2<Float> {
        let w = Float(size.width), h = Float(size.height)
        let c = SIMD2(w, h) / 2
        var d = point - c
        func rotated(_ a: Float) -> SIMD2<Float> { SIMD2(d.x * cos(a) - d.y * sin(a), d.x * sin(a) + d.y * cos(a)) }
        // Starts from rest, so the strokes land on the still picture and the move grows in.
        let ease = min(t / 0.5, 1)
        switch self {
        case .none:
            return point
        case .beat:  // lub-dub, about 70 a minute
            let k = (t * 1.15).truncatingRemainder(dividingBy: 1)
            let lub = exp(-k * 9) * 0.14
            let dub = k > 0.28 ? exp(-(k - 0.28) * 14) * 0.09 : 0
            d *= 1 + (lub + dub) * ease
        case .turn:
            d = rotated(t * 0.5 * ease)
        case .rock:
            d = rotated(0.16 * sin(t * 1.7) * ease)
        case .sway:
            d = rotated(0.13 * sin(t * 3.2) * ease)
            d.x += 0.02 * h * sin(t * 3.2) * ease
        case .flicker:
            let up = max(0, -d.y) / (h * 0.4)  // the tips move most
            d.x += h * 0.025 * up * sin(t * 9 + d.y * 0.05 + phase * 2) * ease
            d.y *= 1 + 0.07 * sin(t * 11 + phase * 6) * ease
        case .roll:
            d.y += h * 0.05 * sin(d.x / w * 14 + t * 3.5) * ease
        case .bounce:
            let hop = abs(sin(t * 3.4))
            d.y -= h * 0.06 * hop * ease
            d.x *= 1 + 0.04 * (1 - hop) * ease
            d.y *= 1 - 0.04 * (1 - hop) * ease
        case .drift:
            d.x += w * 0.04 * sin(t * 1.3) * ease
            d.y += h * 0.02 * sin(t * 2.6) * ease
        case .twinkle:
            d *= 1 + 0.08 * sin(t * 4.5) * ease
            d = rotated(0.12 * sin(t * 2.2) * ease)
        case .fall:  // the lower half keeps falling, a little further each stroke
            d.y += h * 0.02 * sin(t * 2) * ease  // the whole picture bobs
            // Only the rain under the cloud falls, each streak at its own point in the fall.
            if d.y > h * 0.06 { d.y += h * 0.1 * (t * 0.9 + phase).truncatingRemainder(dividingBy: 1) * ease }
        case .drip:  // a tear sliding down and back
            d.y += h * 0.05 * (0.5 - 0.5 * cos(t * 1.8)) * ease
            d *= 1 + 0.03 * sin(t * 3.6) * ease
        case .breathe:
            d *= 1 + 0.04 * sin(t * 2.4) * ease
        }
        return c + d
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
