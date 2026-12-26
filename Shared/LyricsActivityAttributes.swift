#if os(iOS)
import ActivityKit
import Foundation

/// Shared ActivityKit model for the iPhone Lock Screen and Dynamic Island Live Activity.
nonisolated struct LyricsActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable, Sendable {
        var trackTitle: String
        var artist: String
        var currentLine: String
        var nextLine: String?
        var isPlaying: Bool
        var progress: Double
        var accent: WidgetRGB
        var sourceName: String
        var artworkKey: String = ""
        var vinylDegrees: Double = 0
        var spinDuration: Double = 1.0
        /// When the song began and will end, for a bar that moves on its own. Nil while paused.
        var songStart: Date?
        var songEnd: Date?
        /// The app is asleep: show the song, not a line that would stay still.
        var isResting: Bool?
    }

    /// Static identifier for the Live Activity session.
    var sessionID: String

    /// Removes an activity left on show by the sleeping app once its song is over. Called by
    /// whatever iOS wakes first: the app, or the widgets when their timeline runs out.
    @concurrent static func endFinished() async {
        for activity in Activity<LyricsActivityAttributes>.activities {
            let state = activity.content.state
            guard state.isResting == true, let end = state.songEnd, end <= .now else { continue }
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
#endif
