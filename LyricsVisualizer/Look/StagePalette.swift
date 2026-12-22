import AppKit
import SwiftUI

/// The stage's colours: one flat field taken from the album cover and one ink printed on
/// it, like a record sleeve. No gradients, no glow: sung words are full ink, the others
/// the same ink held back.
nonisolated struct StagePalette: Hashable, Sendable {
    var field: AlbumColor.RGB
    var ink: AlbumColor.RGB
    /// Sung words. The same as `ink` on a coloured field; the album colour on black.
    var lit: AlbumColor.RGB
    /// How strong the ink is on words still to come: just enough to be read (3:1, large text).
    var upcoming: Double
    /// Drawn over a moving visual instead of a flat field.
    var isVisual = false

    var isDark: Bool { field.luminance < 0.2 }

    /// - Parameter cover: the cover's main colour, as it is (not brightened).
    static func album(_ cover: AlbumColor.RGB?) -> StagePalette {
        // A cover averages out duller than it looks: give printed ink its strength back.
        let cover = (cover ?? AlbumColor.demo).saturated(by: 1.35)
        // Mid tones carry neither white nor black well, so each colour goes to the side
        // it's closer to: a deep field with light ink, or a bright one with dark ink.
        let isLight = cover.luminance >= 0.2
        let field = cover.withLuminance(isLight ? max(cover.luminance, 0.42) : min(cover.luminance, 0.07))
        let ink = isLight ? field.mixed(with: AlbumColor.RGB(r: 0, g: 0, b: 0), 0.9)
                          : field.mixed(with: AlbumColor.RGB(r: 1, g: 1, b: 1), 0.93)
        return StagePalette(field: field, ink: ink, lit: ink, upcoming: faintest(ink, on: field))
    }

    static func black(_ accent: AlbumColor.RGB?) -> StagePalette {
        let field = AlbumColor.stageBlack
        let ink = AlbumColor.RGB(r: 0.96, g: 0.95, b: 0.93)
        return StagePalette(field: field, ink: ink, lit: accent ?? ink, upcoming: faintest(ink, on: field))
    }

    /// White type over a moving visual: worked out against the brightest the visual may
    /// get, a grey of `StageVisual.maxLuminance`.
    /// White type over the user's own picture, darkened: worked out like the lights.
    static func picture(_ cover: AlbumColor.RGB?) -> StagePalette {
        var palette = visual(cover)
        palette.isVisual = false
        return palette
    }

    static func visual(_ cover: AlbumColor.RGB?) -> StagePalette {
        let brightest = AlbumColor.RGB(r: 1, g: 1, b: 1).withLuminance(StageVisual.maxLuminance)
        let ink = AlbumColor.RGB(r: 0.97, g: 0.96, b: 0.94)
        let lit = cover.map { AlbumColor.guarded($0.saturated(by: 1.35), on: brightest, minimum: 4.5) } ?? ink
        var palette = StagePalette(field: AlbumColor.stageBlack, ink: ink, lit: lit, upcoming: faintest(ink, on: brightest))
        palette.isVisual = true
        return palette
    }

    /// The two colours a visual is lit with: the cover's, and the one opposite it.
    static func visualColors(_ cover: AlbumColor.RGB?, light: AlbumColor.RGB? = nil,
                             second: AlbumColor.RGB? = nil) -> (AlbumColor.RGB, AlbumColor.RGB) {
        // A colour picked by hand is taken as it is, only brought to the lights' brightness.
        let first = light.map { $0.withLuminance(0.3) } ?? (cover ?? AlbumColor.demo).saturated(by: 1.5).withLuminance(0.3)
        let ns = NSColor(srgbRed: first.r, green: first.g, blue: first.b, alpha: 1)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        ns.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        let other = NSColor(hue: (hue + 0.55).truncatingRemainder(dividingBy: 1), saturation: max(saturation, 0.6),
                            brightness: 1, alpha: 1).usingColorSpace(.sRGB)!
        if let second { return (first, second.withLuminance(0.2)) }
        return (first, AlbumColor.RGB(r: other.redComponent, g: other.greenComponent, b: other.blueComponent).withLuminance(0.2))
    }

    static func faintest(_ ink: AlbumColor.RGB, on field: AlbumColor.RGB) -> Double {
        var opacity = 0.34
        while opacity < 0.8, field.mixed(with: ink, opacity).contrast(with: field) < 3.1 { opacity += 0.01 }
        return opacity
    }
}

nonisolated extension AlbumColor.RGB {
    func mixed(with other: AlbumColor.RGB, _ amount: Double) -> AlbumColor.RGB {
        AlbumColor.RGB(r: r + (other.r - r) * amount, g: g + (other.g - g) * amount, b: b + (other.b - b) * amount)
    }

    /// Pushes the channels away from grey; greys stay grey.
    func saturated(by factor: Double) -> AlbumColor.RGB {
        let grey = (r + g + b) / 3
        func push(_ c: Double) -> Double { min(max(grey + (c - grey) * factor, 0), 1) }
        return AlbumColor.RGB(r: push(r), g: push(g), b: push(b))
    }

    /// The same hue, darker or lighter. Going up, it loses saturation only once it's as
    /// bright as the hue gets.
    func withLuminance(_ target: Double) -> AlbumColor.RGB {
        var color = self
        if luminance > target {
            for _ in 0..<200 where color.luminance > target { color = color.mixed(with: .init(r: 0, g: 0, b: 0), 0.02) }
        } else {
            for _ in 0..<200 where color.luminance < target {
                let high = max(color.r, color.g, color.b)
                if high < 0.98, high > 0.01 {
                    let scale = min(1.02, 1 / high)
                    color = AlbumColor.RGB(r: color.r * scale, g: color.g * scale, b: color.b * scale)
                } else {
                    color = color.mixed(with: .init(r: 1, g: 1, b: 1), 0.02)
                }
            }
        }
        return color
    }
}
