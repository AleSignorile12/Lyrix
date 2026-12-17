import Foundation
import Testing
@testable import LyricsVisualizer

/// Demo mode (risk F2): the pretend player behaves like a real one.
struct DemoSourceTests {
    @Test func demoSongParses() {
        let lyrics = LRCParser.parse(DemoSong.lrc)
        #expect(lyrics.lines.count == 17)
        #expect(lyrics.lines.last!.time < DemoSong.duration)
    }

    @Test func playsSeeksAndPauses() async {
        let demo = DemoSource()
        #expect(await demo.readPosition().state == .paused)  // silent until started

        await demo.restart()
        #expect(await demo.readPosition().state == .playing)

        await demo.seek(to: 30)
        let afterSeek = await demo.readPosition().position
        #expect(afterSeek >= 30 && afterSeek < 30.5)

        await demo.playPause()  // pause: the position stops moving
        let paused = await demo.readPosition()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(paused.state == .paused)
        #expect(await demo.readPosition().position == paused.position)
    }

    @Test func alwaysAllowedAndNamed() async {
        let demo = DemoSource()
        #expect(await demo.permission(ask: false) == .granted)
        #expect(await demo.readTrack().id == DemoSong.id)
    }
}
