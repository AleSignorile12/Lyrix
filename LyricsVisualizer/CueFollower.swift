import SwiftUI

extension View {
    /// Keeps `current` on the last cue whose time has passed, sleeping until the next
    /// cue instead of checking every frame. Restarts when the clock re-anchors.
    func followCues(_ times: [Double], clock: PlaybackClock, offset: Double, current: Binding<Int?>) -> some View {
        task(id: CueKey(anchor: clock.anchor, offset: offset, times: times)) {
            while !Task.isCancelled {
                let now = ContinuousClock.now
                let position = clock.position(at: now) + offset
                let index = times.lastIndex { $0 <= position }
                if index != current.wrappedValue { current.wrappedValue = index }
                let next = (index ?? -1) + 1
                guard clock.isRunning, next < times.count else { return }
                try? await Task.sleep(until: now + .seconds(times[next] - position), tolerance: .milliseconds(5))
            }
        }
    }
}

private struct CueKey: Hashable {
    var anchor: PlaybackClock.Anchor
    var offset: Double
    var times: [Double]
}
