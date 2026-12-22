import Testing
import Foundation
@testable import LyricsVisualizer

@MainActor
struct CustomColorsTests {
    private let cover = AlbumColor.RGB(r: 0.8, g: 0.3, b: 0.2)

    @Test func hexRoundTrip() {
        let color = AlbumColor.RGB(r: 1, g: 0.5, b: 0)
        #expect(color.hex == "#FF8000")
        #expect(AlbumColor.RGB(hex: "#FF8000")?.hex == "#FF8000")
        #expect(AlbumColor.RGB(hex: "nope") == nil)
    }

    /// Nothing picked: everything is exactly the album's.
    @Test func untouchedFollowsTheCover() {
        for backdrop in Backdrop.allCases {
            let base: StagePalette = switch backdrop {
            case .album: .album(cover)
            case .black: .black(cover)
            case .visual: .visual(cover)
            case .picture: .picture(cover)
            }
            #expect(base.applying(CustomColors(), backdrop: backdrop) == base)
        }
        #expect(StagePalette.visualColors(cover, light: nil) == StagePalette.visualColors(cover))
    }

    @Test func pickedColoursStayAndTheRestFollow() {
        let red = AlbumColor.RGB(r: 1, g: 0, b: 0), navy = AlbumColor.RGB(r: 0, g: 0, b: 0.3)
        let palette = StagePalette.album(cover).applying(CustomColors(background: navy, words: red), backdrop: .album)
        #expect(palette.field == navy)
        #expect(palette.ink == red)
        #expect(palette.lit == red)  // sung words follow the words when only those were picked
        // Upcoming words are worked out again for the new pair.
        #expect(navy.mixed(with: red, palette.upcoming).contrast(with: navy) >= 3 || palette.upcoming >= 0.79)
    }

    /// The flat background colour only paints the flat background.
    @Test func backgroundOnlyOnTheFlatField() {
        let navy = AlbumColor.RGB(r: 0, g: 0, b: 0.3)
        let black = StagePalette.black(cover)
        #expect(black.applying(CustomColors(background: navy), backdrop: .black).field == black.field)
    }

    @Test func savedAndLoaded() throws {
        let defaults = try #require(UserDefaults(suiteName: "CustomColorsTests"))
        defaults.removePersistentDomain(forName: "CustomColorsTests")
        let colors = CustomColors(sung: AlbumColor.RGB(r: 0, g: 1, b: 0))
        colors.save(defaults)
        #expect(CustomColors.load(defaults) == colors)
        CustomColors().save(defaults)
        #expect(CustomColors.load(defaults).isEmpty)
    }
}

@MainActor
struct CustomBackgroundColorTests {
    @Test func secondLightCanBePicked() {
        let cover = AlbumColor.RGB(r: 0.8, g: 0.3, b: 0.2)
        let green = AlbumColor.RGB(r: 0.1, g: 0.9, b: 0.2)
        let auto = StagePalette.visualColors(cover)
        let picked = StagePalette.visualColors(cover, second: green)
        #expect(picked.0 == auto.0)
        #expect(picked.1 != auto.1)
        #expect(abs(picked.1.luminance - 0.2) < 0.03)
    }

    @Test func tintIsSavedWithTheRest() throws {
        let defaults = try #require(UserDefaults(suiteName: "CustomBackgroundColorTests"))
        defaults.removePersistentDomain(forName: "CustomBackgroundColorTests")
        let colors = CustomColors(lightSecond: AlbumColor.RGB(r: 0, g: 0, b: 1), tint: AlbumColor.RGB(r: 1, g: 0, b: 0))
        colors.save(defaults)
        #expect(CustomColors.load(defaults) == colors)
    }
}
