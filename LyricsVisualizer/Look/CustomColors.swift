import SwiftUI

/// Colours picked by hand. Each one left alone (nil) follows the album cover, so a new song
/// still brings its own colours to everything that wasn't changed.
nonisolated struct CustomColors: Hashable, Sendable {
    /// The flat field behind the words (the "Album color" background).
    var background: AlbumColor.RGB?
    /// The words still to come and the line underneath.
    var words: AlbumColor.RGB?
    /// The words being sung and already sung.
    var sung: AlbumColor.RGB?
    /// The main colour of the moving lights.
    var light: AlbumColor.RGB?
    /// Their second colour; left alone, the one opposite the main colour.
    var lightSecond: AlbumColor.RGB?
    /// A colour over your own picture or video; left alone, it's just darkened.
    var tint: AlbumColor.RGB?

    var isEmpty: Bool { self == CustomColors() }

    private static let key = "customColors"

    static func load(_ defaults: UserDefaults = .standard) -> CustomColors {
        let saved = defaults.dictionary(forKey: key) as? [String: String] ?? [:]
        return CustomColors(background: saved["background"].flatMap(AlbumColor.RGB.init(hex:)),
                            words: saved["words"].flatMap(AlbumColor.RGB.init(hex:)),
                            sung: saved["sung"].flatMap(AlbumColor.RGB.init(hex:)),
                            light: saved["light"].flatMap(AlbumColor.RGB.init(hex:)),
                            lightSecond: saved["lightSecond"].flatMap(AlbumColor.RGB.init(hex:)),
                            tint: saved["tint"].flatMap(AlbumColor.RGB.init(hex:)))
    }

    func save(_ defaults: UserDefaults = .standard) {
        var saved: [String: String] = [:]
        saved["background"] = background?.hex
        saved["words"] = words?.hex
        saved["sung"] = sung?.hex
        saved["light"] = light?.hex
        saved["lightSecond"] = lightSecond?.hex
        saved["tint"] = tint?.hex
        defaults.set(saved, forKey: Self.key)
    }
}

nonisolated extension AlbumColor.RGB {
    /// "#RRGGBB".
    var hex: String {
        func byte(_ c: Double) -> Int { Int((min(max(c, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(r), byte(g), byte(b))
    }

    init?(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(r: Double((value >> 16) & 0xFF) / 255, g: Double((value >> 8) & 0xFF) / 255, b: Double(value & 0xFF) / 255)
    }

    /// A SwiftUI colour as sRGB, for the colour wells.
    init(_ color: Color) {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .white
        self.init(r: ns.redComponent, g: ns.greenComponent, b: ns.blueComponent)
    }
}

extension StagePalette {
    /// The hand-picked colours over the album's. Unsung words are held back again for the
    /// new pair, so they still read as "to come".
    func applying(_ custom: CustomColors, backdrop: Backdrop) -> StagePalette {
        var palette = self
        if backdrop == .album, let background = custom.background { palette.field = background }
        let litFollowsInk = lit == ink
        if let words = custom.words { palette.ink = words }
        if let sung = custom.sung { palette.lit = sung } else if litFollowsInk { palette.lit = palette.ink }
        if custom.words != nil || (backdrop == .album && custom.background != nil) {
            let behind = isVisual || backdrop == .picture
                ? AlbumColor.RGB(r: 1, g: 1, b: 1).withLuminance(StageVisual.maxLuminance) : palette.field
            palette.upcoming = Self.faintest(palette.ink, on: behind)
        }
        return palette
    }

    /// How readable the words are on this background, when it's flat (nil over a light or a
    /// picture, which change all the time).
    var wordsContrast: Double? {
        isVisual ? nil : ink.contrast(with: field)
    }
}
