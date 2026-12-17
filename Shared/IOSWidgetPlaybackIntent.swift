#if os(iOS)
import AppIntents
import Foundation
import MediaPlayer

/// Connects `IOSWidgetPlaybackIntent` (which runs in the host app process via `AudioPlaybackIntent`)
/// to `IOSPlayerModel.shared` without coupling the widget extension to the app module.
@MainActor
enum IOSWidgetCommandRouter {
    static var handler: (@MainActor (String) async -> Void)?
}

/// Interactive iOS widget playback intent. Conforming to `AudioPlaybackIntent` tells iOS
/// to execute `perform()` in the main app process (background, without opening UI) so both
/// Spotify App Remote and Apple Music controls actually work and refresh the widget + Live Activity.
struct IOSWidgetPlaybackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Control LyricsVisualizer Playback"

    @Parameter(title: "Action")
    var action: String

    init() { self.action = "playPause" }
    init(action: String) { self.action = action }

    func perform() async throws -> some IntentResult {
        if let handler = await MainActor.run(body: { IOSWidgetCommandRouter.handler }) {
            await handler(action)
        } else {
            // Fallback if invoked directly inside the widget extension process.
            await MainActor.run {
                let player = MPMusicPlayerController.systemMusicPlayer
                switch action {
                case "playPause":
                    if player.playbackState == .playing { player.pause() } else { player.play() }
                case "next":
                    player.skipToNextItem()
                case "previous":
                    player.skipToPreviousItem()
                default:
                    break
                }
            }
        }
        return .result()
    }
}
#endif
