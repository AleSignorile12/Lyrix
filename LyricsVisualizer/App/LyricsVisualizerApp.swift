import SwiftUI

@main
struct LyricsVisualizerApp: App {
    @State private var app: AppState
    @AppStorage(Pref.showMenuBarItem) private var showMenuBarItem = false

    init() {
        _app = State(initialValue: AppState(model: PlayerModel(), lyrics: LyricsStore()))
    }

    /// Debug builds only: launch with `-LVAppearance light` or `dark` to check both
    /// looks without changing the Mac's own setting.
    private static func applyDebugAppearance() {
        #if DEBUG
        switch UserDefaults.standard.string(forKey: "LVAppearance") {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: break
        }
        #endif
    }

    var body: some Scene {
        // The control center (owner requirement 1).
        Window("Lyrix", id: AppState.mainWindow) {
            ControlCenterView(app: app)
                .onAppear(perform: Self.applyDebugAppearance)
                .modifier(WelcomeAtFirst())
        }
        .defaultSize(width: 960, height: 620)
        .commands { AppCommands(app: app) }

        // By itself the first time, then from the Help menu or the menu bar item.
        Window("Welcome to Lyrix", id: WelcomeView.window) { WelcomeView(app: app) }
            .windowStyle(.hiddenTitleBar)
            .windowResizability(.contentSize)
            .defaultPosition(.center)
            .defaultLaunchBehavior(.suppressed)
            .restorationBehavior(.disabled)
            .commandsRemoved()  // it's in the Help menu, not in Window

        // Window menu → "Sync Debug": positions, error, latency, notification log.
        Window("Sync Debug", id: "debug") {
            DebugView(model: app.model, lyrics: app.lyrics)
                .frame(minWidth: 520, minHeight: 640)
        }
        .defaultLaunchBehavior(.suppressed)

        Settings {
            SettingsView(app: app)
        }

        MenuBarExtra("Lyrix", image: "MenuBarIcon", isInserted: $showMenuBarItem) {
            MenuBarContent(app: app)
        }
        .menuBarExtraStyle(.menu)
    }
}

private struct WelcomeAtFirst: ViewModifier {
    @AppStorage(WelcomeView.seenKey) private var hasSeen = false
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.onAppear {
            // Tests run inside the app: no welcome there.
            guard !hasSeen, ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
            openWindow(id: WelcomeView.window)
        }
    }
}
