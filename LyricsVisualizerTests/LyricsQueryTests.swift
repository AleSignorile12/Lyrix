import Foundation
import Testing
@testable import LyricsVisualizer

/// Risk B2: title variants that miss on LRCLIB's exact lookup.
struct LyricsQueryTests {
    @Test(arguments: [
        ("Here Comes The Sun - Remastered 2009", "Here Comes The Sun"),
        ("I Like It (feat. Bad Bunny & J Balvin)", "I Like It"),
        ("Volare (Nel blu dipinto di blu)", "Volare"),
        ("Song [Live]", "Song"),
        ("Song (feat. X) - 2011 Remaster", "Song"),
        ("Plain Title", "Plain Title"),
        ("APT.", "APT."),
    ])
    func cleansTitles(original: String, expected: String) {
        #expect(LyricsQuery(title: original, artist: "A", duration: 100).cleanedTitle == expected)
    }

    @Test func cacheKeyIgnoresCaseAndSubSecondDuration() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let cache = LyricsCache(folder: folder)
        cache.save(.instrumental, for: LyricsQuery(title: "Song", artist: "Artist", duration: 180.2))
        #expect(cache.result(for: LyricsQuery(title: "song", artist: "ARTIST", duration: 179.9)) == .instrumental)
        try? FileManager.default.removeItem(at: folder)
    }
}
