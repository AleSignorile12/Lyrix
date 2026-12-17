import CoreText
import SwiftUI

/// UserDefaults keys and choices for the Full Screen and Desktop pages.
/// Views read them with @AppStorage.
enum Pref {
    static let pictureDarken = "pictureDarken"
    static let stageLayout = "stageLayout"
    static let miniStyle = "miniStyle"
    static let stageAlignment = "stageAlignment"
    static let keepControlsVisible = "keepControlsVisible"
    static let overlaySize = "overlaySize"
    static let overlayContext = "overlayContext"
    static let overlayBacking = "overlayBacking"
    static let overlayScrim = "overlayScrim"
    static let typeface = "typeface"
    static let overlayTypeface = "overlayTypeface"
    static let stageMoves = "stageMoves"
    static let movesMixed = "stageMovesMixed"
    static let moveStrength = "stageMoveStrength"
    static let colorSource = "colorSource"
    static let backdrop = "backdrop"
    static let stageVisual = "stageVisual"
    static let visualMusic = "visualMusic"
    static let visualShuffle = "visualShuffle"
    static let shuffledVisuals = "shuffledVisuals"
    static let stardustPictures = "stardustPictures"
    static let stardustLine = "stardustLine"
    static let showMenuBarItem = "showMenuBarItem"
    static let followVoice = "followVoice"
    /// Milliseconds added for every song (Settings → Timing), on top of each song's own offset.
    static let globalOffsetMs = "globalOffsetMs"

    static let overlaySizeRange = 24.0...96.0
    static let overlaySizeDefault = 40.0
}

/// How the Mini Player (`⇧⌘M`) looks: compact floating Vinyl Card or miniature Stage.
enum MiniStyle: String, CaseIterable, Identifiable {
    case vinyl, stage
    var id: Self { self }
    var title: String { self == .vinyl ? "Vinyl Card" : "Stage" }
}

/// How the full screen sets the lyrics.
enum StageLayout: String, CaseIterable, Identifiable {
    case poster, word, lines, stardust
    var id: Self { self }
    var title: String { rawValue.capitalized }
    var summary: String {
        switch self {
        case .poster: "Each line set like a poster, edge to edge."
        case .word: "One word at a time, as big as it fits."
        case .lines: "The lyrics scrolling, with the lines around. Best for reading ahead."
        case .stardust: "Each word drawn in specks that fly into place; some words drawn as pictures. Between lines, a spinning record."
        }
    }
}

enum StageAlignment: String, CaseIterable, Identifiable {
    case leading, center
    var id: Self { self }
    var title: String { self == .center ? "Centered" : "Left" }
}

enum ContextLine: String, CaseIterable, Identifiable {
    case previous, next, none
    var id: Self { self }
    var title: String {
        switch self {
        case .previous: "Previous line"
        case .next: "Next line"
        case .none: "None"
        }
    }
}

/// Display faces bundled with the app (SIL OFL 1.1) plus macOS classics, picked for
/// poster character so the lyrics look designed, not typed.
enum Typeface: String, CaseIterable, Identifiable {
    case syne, unbounded, delaGothic, bungee, bebas, anton, chakra, rubikMono, righteous, spaceGrotesk
    case futura, condensed, clarendon, bodoni, helvetica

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

/// How new lines (or words, in Word) come into place on the full screen. Any mix of these,
/// or none.
nonisolated struct StageMoves: OptionSet, Hashable {
    let rawValue: Int
    static let below = StageMoves(rawValue: 1), left = StageMoves(rawValue: 2), right = StageMoves(rawValue: 4)
    static let above = StageMoves(rawValue: 8), zoom = StageMoves(rawValue: 16)
    static let standard: StageMoves = [.below, .left, .right]

    static let choices: [(move: StageMoves, title: String)] = [
        (.below, "From below"), (.left, "From the left"), (.right, "From the right"), (.above, "From above"), (.zoom, "Zoom in"),
    ]
    var list: [StageMoves] { Self.choices.map(\.move).filter(contains) }

    /// The move for one row: the chosen ones take turns, row by row when mixed, else line by line.
    func pick(line: Int, row: Int, mixed: Bool) -> StageMoves? {
        let list = list
        return list.isEmpty ? nil : list[(line + (mixed ? row : 0)) % list.count]
    }
}

/// How far and how long things move: big moves are tiring to sing along to.
enum MoveStrength: String, CaseIterable, Identifiable {
    case gentle, medium, strong
    var id: Self { self }
    var title: String { rawValue.capitalized }
    var amount: Double { switch self { case .gentle: 0.25; case .medium: 0.6; case .strong: 1 } }
    var duration: Double { switch self { case .gentle: 0.3; case .medium: 0.4; case .strong: 0.5 } }
}

/// What's behind the desktop lyrics, from readable anywhere to see-through.
enum OverlayBacking: String, CaseIterable, Identifiable {
    case box, shade, none
    var id: Self { self }
    var title: String {
        switch self {
        case .box: "Dark box"
        case .shade: "Soft shade"
        case .none: "Outline only"
        }
    }
    /// The box over a white window is this grey at worst; text contrast is tested on it.
    nonisolated static let boxOpacity = 0.85
    nonisolated static let boxOverWhite = AlbumColor.RGB(r: 0.15, g: 0.15, b: 0.15)
}

/// The desktop lyrics' lit words.
enum ColorSource: String, CaseIterable, Identifiable {
    case album, system
    var id: Self { self }
    var title: String { self == .album ? "Album color" : "White" }
}

enum Backdrop: String, CaseIterable, Identifiable {
    case album, black, visual, picture
    var id: Self { self }
    var title: String {
        switch self {
        case .album: "Album color"
        case .black: "Black"
        case .visual: "Moving light"
        case .picture: "Your own"
        }
    }
}
