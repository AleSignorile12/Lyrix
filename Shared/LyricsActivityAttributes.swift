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
    }

    /// Static identifier for the Live Activity session.
    var sessionID: String
}
#endif
