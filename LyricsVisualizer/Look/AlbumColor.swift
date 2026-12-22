import AppKit
import SwiftUI

/// The album colour that tints the app (brief §6): one colour from the artwork,
/// made light enough to read as text on the stage's near-black.
nonisolated enum AlbumColor {
    /// The stage backdrop, #0B0B10.
    static let stageBlack = RGB(r: 11 / 255, g: 11 / 255, b: 16 / 255)
    /// Coral, for the demo song and as a placeholder.
    static let demo = RGB(r: 0.96, g: 0.45, b: 0.38)

    nonisolated struct RGB: Hashable, Sendable {
        var r, g, b: Double
        var color: Color { Color(red: r, green: g, blue: b) }

        /// WCAG relative luminance.
        var luminance: Double {
            func channel(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
        }

        func contrast(with other: RGB) -> Double {
            let (a, b) = (luminance, other.luminance)
            return (max(a, b) + 0.05) / (min(a, b) + 0.05)
        }
    }

    /// Downsamples to 32×32, sorts the pixels into 12 hue groups (vivid, bright pixels
    /// count most) and averages the strongest group. Averaging the whole cover mixed a
    /// blue sky and a red jacket into grey (seen 11 Dec with real Spotify art).
    static func dominant(in image: CGImage) -> RGB? {
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))

        let groups = 12
        var sums = [(r: Double, g: Double, b: Double, weight: Double)](repeating: (0, 0, 0, 0), count: groups + 1)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[i]) / 255, g = Double(pixels[i + 1]) / 255, b = Double(pixels[i + 2]) / 255
            let high = max(r, g, b), low = min(r, g, b)
            let saturation = high == 0 ? 0 : (high - low) / high
            // Greys and near-blacks go in their own group, used only if nothing is vivid.
            var group = groups
            if saturation > 0.2, high > 0.15 {
                var hue: Double
                let delta = high - low
                if high == r { hue = (g - b) / delta } else if high == g { hue = 2 + (b - r) / delta } else { hue = 4 + (r - g) / delta }
                hue = (hue / 6).truncatingRemainder(dividingBy: 1)
                if hue < 0 { hue += 1 }
                group = min(Int(hue * Double(groups)), groups - 1)
            }
            // Saturation squared: a smaller vivid area beats a large pale one (a red
            // jacket over a pale sky gives red; it's an accent colour).
            let weight = group == groups ? 0.05 : saturation * saturation * high
            let sum = sums[group]
            sums[group] = (sum.r + r * weight, sum.g + g * weight, sum.b + b * weight, sum.weight + weight)
        }
        let vivid = sums[0..<groups].enumerated().max { $0.element.weight < $1.element.weight }
        // A mostly grey cover keeps its grey; otherwise the strongest hue wins.
        let chosen = (vivid.map { $0.element.weight > 0.5 } ?? false) ? vivid!.element : sums[groups]
        guard chosen.weight > 0 else { return nil }
        return RGB(r: chosen.r / chosen.weight, g: chosen.g / chosen.weight, b: chosen.b / chosen.weight)
    }

    /// Contrast guard: raises the colour's brightness (keeping its hue and saturation)
    /// until it reaches 4.5:1 on the stage black; only if full brightness isn't enough
    /// does it lose saturation. Mixing in white washed deep blues out to grey (11 Dec).
    static func guarded(_ color: RGB, on background: RGB = stageBlack, minimum: Double = 4.5) -> RGB {
        guard color.contrast(with: background) < minimum else { return color }
        let ns = NSColor(srgbRed: color.r, green: color.g, blue: color.b, alpha: 1)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        ns.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        func rgb(_ s: CGFloat, _ b: CGFloat) -> RGB {
            let c = NSColor(hue: hue, saturation: s, brightness: b, alpha: 1).usingColorSpace(.sRGB)!
            return RGB(r: c.redComponent, g: c.greenComponent, b: c.blueComponent)
        }
        var b = brightness
        while b < 1, rgb(saturation, b).contrast(with: background) < minimum { b = min(b + 0.02, 1) }
        var s = saturation
        while s > 0, rgb(s, b).contrast(with: background) < minimum { s = max(s - 0.02, 0) }
        return rgb(s, b)
    }

    /// Without artwork (Spotify for now, see design-direction-notes.md): a steady colour
    /// made from the album name, so each album keeps its own colour.
    static func fallback(for key: String) -> RGB {
        let hash = key.unicodeScalars.reduce(UInt32(5381)) { ($0 &* 33) &+ $1.value }
        let hue = Double(hash % 360) / 360
        let ns = NSColor(hue: hue, saturation: 0.55, brightness: 0.9, alpha: 1).usingColorSpace(.sRGB)!
        return guarded(RGB(r: ns.redComponent, g: ns.greenComponent, b: ns.blueComponent))
    }
}
