import AppKit
import CoreText
import Testing
@testable import LyricsVisualizer

/// Brief §5/§9: word states differ by luminance, and accessibility beats expression.
struct KaraokeStyleTests {
    /// White at `opacity` over the stage black.
    private func onStage(_ opacity: Double) -> AlbumColor.RGB {
        let black = AlbumColor.stageBlack
        return AlbumColor.RGB(r: black.r + (1 - black.r) * opacity,
                              g: black.g + (1 - black.g) * opacity,
                              b: black.b + (1 - black.b) * opacity)
    }

    @Test func upcomingWordsReachLargeTextContrast() {
        // Stage and overlay text is 24 pt bold or more: WCAG asks 3:1 for large text.
        #expect(onStage(KaraokeStyle.upcoming).contrast(with: AlbumColor.stageBlack) >= 3)
        #expect(onStage(KaraokeStyle.upcomingIncreased).contrast(with: AlbumColor.stageBlack) >= 4.5)
    }
}

struct AlbumColorTests {
    @Test(arguments: [AlbumColor.RGB(r: 0.1, g: 0.05, b: 0.3),   // dark navy artwork
                      AlbumColor.RGB(r: 0.4, g: 0, b: 0),        // deep red
                      AlbumColor.RGB(r: 0, g: 0, b: 0)])         // black
    func guardMakesDarkColoursReadable(color: AlbumColor.RGB) {
        #expect(AlbumColor.guarded(color).contrast(with: AlbumColor.stageBlack) >= 4.5)
    }

    @Test func guardKeepsDeepColoursVivid() {
        // A deep sky blue (real Spotify cover, 11 Dec) stays clearly blue, not grey.
        let blue = AlbumColor.guarded(AlbumColor.RGB(r: 0.06, g: 0.2, b: 0.4))
        #expect(blue.contrast(with: AlbumColor.stageBlack) >= 4.5)
        #expect(blue.b > 0.9 && blue.r < 0.35)
    }

    @Test func guardLeavesBrightColoursAlone() {
        let coral = AlbumColor.demo
        #expect(AlbumColor.guarded(coral) == coral)
    }

    @Test func fallbackIsSteadyAndReadable() {
        let a = AlbumColor.fallback(for: "Artist|Album")
        #expect(a == AlbumColor.fallback(for: "Artist|Album"))
        #expect(a.contrast(with: AlbumColor.stageBlack) >= 4.5)
    }

    @Test func twoStrongColoursGiveOneOfThemNotAMix() throws {
        // Half sky blue, half red (a bit more vivid): red, not a grey/purple average.
        let color = try dominant { x, _ in x < 4 ? (40, 140, 230) : (230, 20, 20) }
        #expect(color.r > 0.75 && color.g < 0.2 && color.b < 0.2)
    }

    @Test func greyCoverStaysGrey() throws {
        let color = try dominant { _, _ in (120, 120, 120) }
        #expect(abs(color.r - color.g) < 0.02 && abs(color.g - color.b) < 0.02)
    }

    private func dominant(_ pixel: (Int, Int) -> (UInt8, UInt8, UInt8)) throws -> AlbumColor.RGB {
        let side = 8
        var pixels = [UInt8](repeating: 255, count: side * side * 4)
        for y in 0..<side { for x in 0..<side {
            let i = (y * side + x) * 4
            (pixels[i], pixels[i + 1], pixels[i + 2]) = pixel(x, y)
        }}
        let context = try #require(CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8,
                                             bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(context.makeImage())
        return try #require(AlbumColor.dominant(in: image))
    }

    @Test func vividPixelsWinOverGrey() throws {
        // Left half grey, right half red: the result leans red.
        let side = 8
        var pixels = [UInt8](repeating: 255, count: side * side * 4)
        for y in 0..<side { for x in 0..<side {
            let i = (y * side + x) * 4
            let (r, g, b): (UInt8, UInt8, UInt8) = x < side / 2 ? (128, 128, 128) : (230, 20, 20)
            pixels[i] = r; pixels[i + 1] = g; pixels[i + 2] = b
        }}
        let context = try #require(CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8,
                                             bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(context.makeImage())
        let color = try #require(AlbumColor.dominant(in: image))
        #expect(color.r > 0.75 && color.g < 0.3)
    }
}

/// The desktop lyrics sit on anything; the worst case is a white window behind the box.
struct OverlayContrastTests {
    private let box = OverlayBacking.boxOverWhite
    private func white(_ opacity: Double) -> AlbumColor.RGB { box.mixed(with: .init(r: 1, g: 1, b: 1), opacity) }

    @Test func everyWordIsReadableOverWhite() {
        #expect(abs(1 - OverlayBacking.boxOpacity - box.r) < 0.001)
        #expect(white(1).contrast(with: box) >= 7)
        #expect(white(KaraokeStyle.overlayUpcoming).contrast(with: box) >= 4.5)
        #expect(white(KaraokeStyle.context).contrast(with: box) >= 4.5)
    }

    @Test(arguments: [AlbumColor.RGB(r: 0.06, g: 0.2, b: 0.4), .init(r: 0.6, g: 0, b: 0), .init(r: 0.2, g: 0.1, b: 0.5)])
    func albumColouredWordsStandOutByBrightness(cover: AlbumColor.RGB) {
        let lit = AlbumColor.guarded(cover, on: box, minimum: 8)
        #expect(lit.contrast(with: box) >= 8)
        #expect(lit.contrast(with: white(KaraokeStyle.overlayUpcoming)) >= 1.4)
    }
}

struct StageMovesTests {
    @Test func mixedRowsTakeTurns() {
        let moves: StageMoves = [.below, .left, .zoom]
        #expect((0..<4).map { moves.pick(line: 0, row: $0, mixed: true) } == [.below, .left, .zoom, .below])
        #expect((0..<3).map { moves.pick(line: 1, row: $0, mixed: false) } == [.left, .left, .left])
    }

    @Test func noMovesMeansNothingMoves() {
        #expect(StageMoves().pick(line: 3, row: 1, mixed: true) == nil)
        #expect(StageMoves.choices.reduce(StageMoves()) { $0.union($1.move) }.list.count == 5)
    }
}

struct StagePaletteTests {
    nonisolated private static let covers = [
        AlbumColor.RGB(r: 0.06, g: 0.2, b: 0.4), .init(r: 0.9, g: 0.1, b: 0.1), .init(r: 0.95, g: 0.85, b: 0.2),
        .init(r: 0.5, g: 0.5, b: 0.5), .init(r: 0, g: 0, b: 0), .init(r: 1, g: 1, b: 1),
        .init(r: 0.45, g: 0.6, b: 0.45), AlbumColor.demo,
    ]

    @Test(arguments: covers)
    func inkIsReadableOnEveryCover(cover: AlbumColor.RGB) {
        for palette in [StagePalette.album(cover), .black(AlbumColor.guarded(cover))] {
            #expect(palette.ink.contrast(with: palette.field) >= 7)
            #expect(palette.lit.contrast(with: palette.field) >= 4.5)
            let upcoming = palette.field.mixed(with: palette.ink, palette.upcoming)
            #expect(upcoming.contrast(with: palette.field) >= 3)
            // Sung and unsung words stay clearly apart.
            #expect(palette.upcoming <= 0.65)
        }
    }

    /// White type over a moving visual, checked against the brightest it may get.
    @Test(arguments: covers)
    func typeIsReadableOverTheVisual(cover: AlbumColor.RGB) {
        let palette = StagePalette.visual(cover)
        let brightest = AlbumColor.RGB(r: 1, g: 1, b: 1).withLuminance(StageVisual.maxLuminance)
        #expect(palette.ink.contrast(with: brightest) >= 4.5)
        #expect(palette.lit.contrast(with: brightest) >= 4.5)
        #expect(brightest.mixed(with: palette.ink, palette.upcoming).contrast(with: brightest) >= 3)
        #expect(palette.upcoming <= 0.7)
    }

    @Test func fieldKeepsTheCoversColour() {
        let blue = StagePalette.album(.init(r: 0.06, g: 0.2, b: 0.4)).field
        #expect(blue.b > blue.r * 2)
        let yellow = StagePalette.album(.init(r: 0.95, g: 0.85, b: 0.2)).field
        #expect(yellow.r > yellow.b * 2)
    }
}

@MainActor
struct PosterLayoutTests {
    private let box = CGSize(width: 1300, height: 700)

    @Test(arguments: [["hey"], ["sing", "it", "out", "loud"], ["a", "b"],
                      "this is a much longer line with far too many words to ever fit in only one row of type".split(separator: " ").map(String.init)],
          Typeface.allCases)
    func everyWordFitsInOrder(words: [String], typeface: Typeface) {
        let block = PosterLayout.block(words, typeface: typeface, in: box)
        #expect(block.rows.flatMap { Array($0.words) } == Array(words.indices))
        #expect(block.rows.count <= PosterLayout.maxRows)
        #expect(block.size.width <= box.width + 1 && block.size.height <= box.height + 1)
        // Rows never overlap.
        for (above, below) in zip(block.rows, block.rows.dropFirst()) { #expect(above.top + above.height < below.top) }
    }

    /// Natural letter spacing (no stretched tracking) with symmetric left and right margins.
    @Test(arguments: ["sing it out loud", "we ran", "one two three four five", "I love you",
                      "and all the lights are fading out over the city tonight"], Typeface.allCases)
    func rowsHaveNaturalTrackingAndSymmetricMargins(line: String, typeface: Typeface) {
        let words = line.split(separator: " ").map(String.init)
        let block = PosterLayout.block(words, typeface: typeface, in: box)
        #expect(abs(block.size.width - box.width) < 1)
        for row in block.rows {
            #expect(row.tracking == 0)
            let text = NSAttributedString(string: words[row.words].joined(separator: " "),
                                          attributes: [.font: typeface.nsFont(size: row.fontSize)])
            let ink = CTLineGetBoundsWithOptions(CTLineCreateWithAttributedString(text), .useGlyphPathBounds)
            let leftMargin = row.x + ink.minX
            let rightMargin = box.width - (row.x + ink.maxX)
            #expect(leftMargin >= -2 && rightMargin >= -2)
            #expect(abs(leftMargin - rightMargin) < 3)
        }
    }

    @Test(arguments: Typeface.allCases)
    func everyBundledAndSystemTypefaceLoads(typeface: Typeface) {
        let font = typeface.nsFont(size: 32)
        #expect(font.fontName == typeface.postScriptName)
    }

    @Test(arguments: [("Song (feat. Someone)", "Song"), ("Song - Remastered 2011", "Song"), ("(Sittin') Outside", "(Sittin') Outside"), ("Plain", "Plain")])
    func titlesAreShortenedForTheStage(title: String, short: String) {
        let track = TrackInfo(id: "1", title: title, artist: "", album: "", duration: 100, rawDuration: 100)
        #expect(track.shortTitle == short)
    }
}
