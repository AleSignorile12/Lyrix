import SwiftUI

/// Feature #11: three dots that fill over an instrumental break (or a long intro),
/// so you can see when the singing comes back.
///
/// Cost (measured 10 Dec): a per-frame SwiftUI animation re-laid out the window up to
/// 120 times a second, about 12% CPU during every break. A slow fill doesn't need
/// that, so the dots step 10 times a second, each time computed from the clock (so they
/// can't drift from the song), and only while this break is current and playing.
struct GapDots: View {
    let start: Double  // lyric time the break starts
    let end: Double    // lyric time the next line is due
    let clock: PlaybackClock
    let offset: Double
    let isCurrent: Bool
    let size: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Reduce Motion: the dots stay still (HIG Motion).
        let live = isCurrent && clock.isRunning && !reduceMotion
        TimelineView(.animation(minimumInterval: 0.1, paused: !live)) { _ in
            DotsFill(progress: progress, size: size)
        }
        .frame(height: size * 2.6, alignment: .leading)  // about one text line
    }

    private var progress: Double {
        guard isCurrent, !reduceMotion else { return 0 }
        return min(max((clock.position() + offset - start) / (end - start), 0), 1)
    }
}

/// Each dot fills during its own third of the break.
private struct DotsFill: View {
    let progress: Double
    let size: Double

    var body: some View {
        HStack(spacing: size * 0.6) {
            ForEach(0..<3, id: \.self) { dot in
                let fill = min(max(progress * 3 - Double(dot), 0), 1)
                Circle()
                    .fill(.primary)
                    .frame(width: size, height: size)
                    .opacity(0.3 + 0.7 * fill)
                    .scaleEffect(0.85 + 0.15 * fill)
            }
        }
    }
}
