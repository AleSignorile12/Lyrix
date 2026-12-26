import SwiftUI

@main
struct LyricsVisualizerApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var app: AppState
    @AppStorage(Pref.showMenuBarItem) private var showMenuBarItem = false

    init() {
        let app = AppState(model: PlayerModel(), lyrics: LyricsStore())
        _app = State(initialValue: app)
        delegate.app = app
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

/// A click on the Dock icon brings the main window back. macOS does it only when no window at
/// all is open, and the Mini Player counts as one.
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var app: AppState?

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        // In full screen the click only comes back to the lyrics.
        guard let app, !app.isShowing(.stage) else { return true }
        app.reopenMainWindow()
        return false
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
