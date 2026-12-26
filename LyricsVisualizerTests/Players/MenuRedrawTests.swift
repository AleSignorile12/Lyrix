import Observation
import Synchronization
import Testing
@testable import LyricsVisualizer

/// A menu made again while it's open loses the pointer and closes its submenus, so what the
/// menus read may change on play, pause and a new song, never with every reading (26 Dec).
struct MenuRedrawTests {
    @Test func readingsWhilePlayingLeaveTheMenusAlone() async {
        let model = PlayerModel()
        await model.setDemo(true)
        await model.poll()  // the first two readings settle the clock
        #expect(model.isPlaying)

        let changed = Mutex(false)
        withObservationTracking {
            _ = (model.isPlaying, model.track, model.activeKind)
        } onChange: {
            changed.withLock { $0 = true }
        }
        for _ in 1...3 { await model.poll() }
        #expect(!changed.withLock { $0 })

        await model.send(.playPause)
        #expect(!model.isPlaying)
        #expect(changed.withLock { $0 })
        await model.setDemo(false)
    }
}
