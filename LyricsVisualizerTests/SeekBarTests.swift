import Testing
@testable import LyricsVisualizer

struct SeekBarTests {
    @Test func mapsTheMouseToSongTime() {
        #expect(SeekBar.seconds(at: 0, width: 200, duration: 181) == 0)
        #expect(SeekBar.seconds(at: 100, width: 200, duration: 181) == 90)
    }

    @Test func staysInsideTheSong() {
        #expect(SeekBar.seconds(at: -50, width: 200, duration: 181) == 0)
        #expect(SeekBar.seconds(at: 500, width: 200, duration: 181) == 180)  // not past the end: it would skip
        #expect(SeekBar.seconds(at: 10, width: 0, duration: 181) == 0)
    }
}
