import SwiftUI

/// How strongly lines are dimmed. Kept in one place because a unit test checks
/// every combination against WCAG contrast 4.5:1 (Core #8, risk D2).
nonisolated enum LyricsStyle {
    /// Lines other than the current one, on top of the label colour.
    static let otherLineOpacity = 0.75
    /// The same, with Increase Contrast on.
    static let otherLineOpacityIncreased = 0.9
    /// The whole view while paused: dimmed, not hidden (HIG).
    static let pausedOpacity = 0.9
    /// With Increase Contrast, paused lines stay at full strength.
    static let pausedOpacityIncreased = 1.0

    static func otherLine(increased: Bool) -> Double {
        increased ? otherLineOpacityIncreased : otherLineOpacity
    }

    static func paused(increased: Bool) -> Double {
        increased ? pausedOpacityIncreased : pausedOpacity
    }
}
