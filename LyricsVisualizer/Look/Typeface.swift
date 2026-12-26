import CoreText
import SwiftUI

/// Display faces bundled with the app (SIL OFL 1.1) plus macOS classics, picked for
/// poster character so the lyrics look designed, not typed.
enum Typeface: String, CaseIterable, Identifiable {
    case syne, unbounded, delaGothic, bungee, bebas, anton, chakra, rubikMono, righteous, spaceGrotesk
    case futura, condensed, clarendon, bodoni, helvetica

    /// The one in use until another is chosen.
    static let standard = Typeface.syne

    var id: Self { self }
    var title: String {
        switch self {
        case .syne: "Syne"
        case .unbounded: "Unbounded"
        case .delaGothic: "Dela Gothic One"
        case .bungee: "Bungee"
        case .bebas: "Bebas Neue"
        case .anton: "Anton"
        case .chakra: "Chakra Petch"
        case .rubikMono: "Rubik Mono"
        case .righteous: "Righteous"
        case .spaceGrotesk: "Space Grotesk"
        case .futura: "Futura Condensed"
        case .condensed: "Helvetica Condensed"
        case .clarendon: "Clarendon"
        case .bodoni: "Bodoni"
        case .helvetica: "Helvetica"
        }
    }
    var postScriptName: String {
        switch self {
        case .syne: "Syne-ExtraBold"
        case .unbounded: "Unbounded-Black"
        case .delaGothic: "DelaGothicOne-Regular"
        case .bungee: "Bungee-Regular"
        case .bebas: "BebasNeue-Regular"
        case .anton: "Anton-Regular"
        case .chakra: "ChakraPetch-Bold"
        case .rubikMono: "RubikMonoOne-Regular"
        case .righteous: "Righteous-Regular"
        case .spaceGrotesk: "SpaceGrotesk-Bold"
        case .futura: "Futura-CondensedExtraBold"
        case .condensed: "HelveticaNeue-CondensedBlack"
        case .clarendon: "Superclarendon-Black"
        case .bodoni: "BodoniSvtyTwoITCTT-Bold"
        case .helvetica: "HelveticaNeue-Bold"
        }
    }
    /// Display/condensed poster faces set in capitals when big (Poster and Word).
    var isCaps: Bool {
        switch self {
        case .futura, .condensed, .bebas, .anton, .bungee, .rubikMono, .unbounded: true
        default: false
        }
    }

    private static let registerBundledFonts: Void = {
        let bundles = [Bundle.main] + Bundle.allBundles.filter { $0.bundleIdentifier?.hasPrefix("com.alessandrosignorile.LyricsVisualizer") == true }
        var seen = Set<URL>()
        for bundle in bundles {
            let direct = bundle.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? []
            let nested = bundle.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") ?? []
            for url in direct + nested where seen.insert(url).inserted {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }()

    func font(size: CGFloat) -> Font { Font(nsFont(size: size)) }

    func nsFont(size: CGFloat) -> NSFont {
        _ = Self.registerBundledFonts
        return NSFont(name: postScriptName, size: size) ?? .systemFont(ofSize: size, weight: .heavy)
    }
}
