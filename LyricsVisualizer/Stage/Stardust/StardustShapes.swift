import AppKit
import simd
import SwiftUI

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
