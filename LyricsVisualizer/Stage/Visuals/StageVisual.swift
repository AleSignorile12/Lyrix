import SwiftUI

/// The moving backgrounds. Made from scratch, in the spirit of macro "chemical light"
/// title sequences: light, film and colour, never a copy of one.
enum StageVisual: String, CaseIterable, Identifiable {
    case silk, beads, drops, prism, halftone, space, aurora, tunnel, horizon, marble, bokeh, waves, halo,
         beam, flare, dither, ember, swirl, lines, pixels, plasma, caustics
    var id: Self { self }
    var title: String {
        switch self {
        case .silk: "Silk"
        case .beads: "Light beads"
        case .drops: "Drops"
        case .prism: "Prism"
        case .halftone: "Halftone"
        case .space: "Deep space"
        case .aurora: "Aurora"
        case .tunnel: "Tunnel"
        case .horizon: "Horizon"
        case .marble: "Marble"
        case .bokeh: "Bokeh"
        case .waves: "Waves"
        case .halo: "Halo"
        case .beam: "Beam"
        case .flare: "Flare"
        case .dither: "Dither"
        case .ember: "Ember"
        case .swirl: "Swirl"
        case .lines: "Lines"
        case .pixels: "Pixels"
        case .plasma: "Plasma"
        case .caustics: "Caustics"
        }
    }
    var summary: String {
        switch self {
        case .silk: "Ribbons of light arching over a dark horizon, twisting and swelling on the beat."
        case .beads: "A row of light beads in two colours, marching one step a beat."
        case .drops: "Glowing drops on a slowly bending grid."
        case .prism: "Stripes of light, each reaching out on its own with the music like an equalizer."
        case .halftone: "A slow shape of light printed in dots, the dots swelling on the beat."
        case .space: "A band of nebula across the night, stars streaking past, surging on every beat."
        case .aurora: "Curtains of northern lights swaying over a starry sky."
        case .tunnel: "Rings of light rushing toward you, one ring further on every beat."
        case .horizon: "A striped sun setting behind a glowing grid that rolls in on the beat."
        case .marble: "Ink folding into itself like marbled paper, its veins flaring on the beat."
        case .bokeh: "Soft out-of-focus lights drifting up, some swelling on the beat."
        case .waves: "Lines of light running across like sound on a scope, swinging on each beat."
        case .halo: "A grainy ring of light around a dark centre, breathing out on every beat."
        case .beam: "A beam of light rising from the horizon, flaring on every beat."
        case .flare: "A wide streak of light across the middle, like a lens catching the sun."
        case .dither: "A slow gradient drawn in a fine pattern of dots, like an old screen."
        case .ember: "A warm glow rising from below, grainy, swelling on every beat."
        case .swirl: "Petals of colour turning round a bright centre, a little further each beat."
        case .lines: "A slow shape of light drawn in lines that thicken where it's bright."
        case .pixels: "A gradient in big square pixels, a few lighting up on every beat."
        case .plasma: "Bands of colour flowing into each other, like an old demo."
        case .caustics: "Light rippling on the floor of a pool, the ripples quickening on the beat."
        }
    }
    var index: Int32 { Int32(StageVisual.allCases.firstIndex(of: self)!) }

    /// Folders the lights are shown in, like the wallpaper groups in System Settings.
    enum Family: String, CaseIterable, Identifiable {
        case grain, print, retro, nature
        var id: Self { self }
        var title: String {
            switch self {
            case .grain: "Grainy light"
            case .print: "Dots & stripes"
            case .retro: "Retro"
            case .nature: "Sky & ink"
            }
        }
        var members: [StageVisual] {
            switch self {
            case .grain: [.silk, .halo, .beam, .flare, .ember, .swirl]
            case .print: [.halftone, .dither, .lines, .prism, .beads]
            case .retro: [.horizon, .tunnel, .waves, .pixels, .plasma]
            case .nature: [.space, .aurora, .caustics, .bokeh, .marble, .drops]
            }
        }
    }

    /// Brightest the background may get, so white type keeps 4.5:1 and unsung words 3:1
    /// (StagePalette.visual, tested in StagePaletteTests).
    nonisolated static let maxLuminance = 0.12

    /// The shuffle's choice, saved as "silk,beads".
    static func set(from text: String) -> Set<StageVisual> {
        Set(text.split(separator: ",").compactMap { StageVisual(rawValue: String($0)) })
    }
    static func text(from set: Set<StageVisual>) -> String {
        allCases.filter(set.contains).map(\.rawValue).joined(separator: ",")
    }
}
