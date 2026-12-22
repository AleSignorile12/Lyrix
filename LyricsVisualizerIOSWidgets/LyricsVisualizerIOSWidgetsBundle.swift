import SwiftUI
import WidgetKit

@main
struct LyricsVisualizerIOSWidgetsBundle: WidgetBundle {
    var body: some Widget {
        LyricsPhoneWidget()
        VinylWidget()
        LyricsLiveActivityWidget()
    }
}
