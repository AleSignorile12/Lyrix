import SwiftUI

@main
struct LyricsVisualizerIOSApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = IOSPlayerModel.shared

    init() {
        let shared = IOSPlayerModel.shared
        IOSWidgetCommandRouter.handler = { action in
            await shared.handleWidgetCommand(action)
        }
    }

    var body: some Scene {
        WindowGroup {
            IOSContentView(model: model)
                .task { model.startIfOpen() }
                .onOpenURL { url in model.handleOpenURL(url) }
                .onChange(of: scenePhase) { _, newPhase in
                    model.handleScenePhase(newPhase)
                }
        }
    }
}
