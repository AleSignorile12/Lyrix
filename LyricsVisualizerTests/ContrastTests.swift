import AppKit
import Testing
@testable import LyricsVisualizer

/// Core #8 / risk D2: dimmed lyric lines must still reach WCAG 4.5:1 against the
/// window, in light and dark mode, playing and paused, with and without
/// Increase Contrast. Uses the real system colours for each appearance.
struct ContrastTests {
    nonisolated static let appearances: [NSAppearance.Name] = [
        .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
    ]

    @Test(arguments: appearances, [false, true])
    func dimmedLinesAreReadable(appearance name: NSAppearance.Name, paused: Bool) throws {
        let appearance = try #require(NSAppearance(named: name))
        let increased = name.rawValue.contains("Accessibility")  // the high-contrast appearances
        var text = (r: 0.0, g: 0.0, b: 0.0, a: 0.0)
        var window = text
        appearance.performAsCurrentDrawingAppearance {
            text = Self.rgba(.labelColor)
            window = Self.rgba(.windowBackgroundColor)
        }
        // SwiftUI .primary = labelColor; then our opacities on top.
        let alpha = text.a * LyricsStyle.otherLine(increased: increased)
            * (paused ? LyricsStyle.paused(increased: increased) : 1)
        let mixed = (r: text.r * alpha + window.r * (1 - alpha),
                     g: text.g * alpha + window.g * (1 - alpha),
                     b: text.b * alpha + window.b * (1 - alpha))
        let ratio = Self.contrast(Self.luminance(mixed), Self.luminance((window.r, window.g, window.b)))
        print("contrast \(name.rawValue) paused=\(paused): \(String(format: "%.2f", ratio)):1")
        #expect(ratio >= 4.5, "\(name.rawValue) paused=\(paused): \(ratio)")
    }

    static func rgba(_ color: NSColor) -> (r: Double, g: Double, b: Double, a: Double) {
        let c = color.usingColorSpace(.sRGB)!
        return (c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent)
    }

    /// WCAG relative luminance from sRGB components.
    static func luminance(_ c: (r: Double, g: Double, b: Double)) -> Double {
        func lin(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
    }

    static func contrast(_ a: Double, _ b: Double) -> Double {
        (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}
