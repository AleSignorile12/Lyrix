import Foundation
import Testing
@testable import LyricsVisualizer

struct TimeLimitTests {
    @Test func returnsTheValueWhenInTime() async {
        #expect(await withTimeLimit(.seconds(5)) { 42 } == 42)
    }

    @Test func givesUpOnAHungCall() async {
        let start = ContinuousClock.now
        let value = await withTimeLimit(.milliseconds(100)) { Thread.sleep(forTimeInterval: 1.5); return 42 }
        #expect(value == nil)
        #expect(ContinuousClock.now - start < .seconds(1))
    }
}
