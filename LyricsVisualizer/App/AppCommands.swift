import SwiftUI

/// Lyrics text size (Core #8). macOS has no Dynamic Type, so the app offers its own,
/// up to 250% (HIG: text should still work at 200%).
enum TextScale {
    static let key = "lyricsTextScale"
    static let `default` = 1.0
    static let range = 0.7...2.5
    static let step = 0.1

    static func adjusted(_ scale: Double, by delta: Double) -> Double {
        let stepsPerUnit = (1 / step).rounded()  // see TimingOffsets.adjusted
        return min(max(((scale + delta) * stepsPerUnit).rounded() / stepsPerUnit, range.lowerBound), range.upperBound)
    }
}

/// Menu bar commands. Items are disabled, never hidden, when they don't apply (HIG Menus).
struct AppCommands: Commands {
    let app: AppState
    private var model: PlayerModel { app.model }
    private var lyrics: LyricsStore { app.lyrics }
    @AppStorage(TextScale.key) private var textScale = TextScale.default
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        let _ = app.openMainWindow = { [openWindow] in openWindow(id: AppState.mainWindow) }
        // File menu: your own synced lyrics for the song that's playing (Plan B, offline).
        // The control center presents the Open panel, so bring it up first.
        CommandGroup(replacing: .newItem) {
            Button("Open Lyrics File…") {
                openWindow(id: AppState.mainWindow)
                lyrics.isChoosingFile = true
            }
            .keyboardShortcut("o")
            .disabled(model.track == nil)
        }

        // View menu: the main window's pages, ⌘1–⌘3.
        CommandGroup(before: .sidebar) {
            ForEach(AppState.Page.allCases) { page in
                Button(page.rawValue) {
                    app.page = page
                    openWindow(id: AppState.mainWindow)
                }
                .keyboardShortcut(page.shortcut)
            }
            Divider()
        }

        // View menu: text size, like Bigger/Smaller in other Mac apps.
        CommandGroup(before: .toolbar) {
            Button("Bigger Text") { textScale = TextScale.adjusted(textScale, by: TextScale.step) }
                .keyboardShortcut("+")
                .disabled(textScale >= TextScale.range.upperBound)
            Button("Smaller Text") { textScale = TextScale.adjusted(textScale, by: -TextScale.step) }
                .keyboardShortcut("-")
                .disabled(textScale <= TextScale.range.lowerBound)
            Button("Actual Size") { textScale = TextScale.default }
                .keyboardShortcut("0")
                .disabled(textScale == TextScale.default)
            Divider()
        }

        CommandGroup(replacing: .help) {
            Button("Welcome to Lyrix") { openWindow(id: WelcomeView.window) }
        }

        CommandMenu("Lyrics") {
            Button(app.lyricsOn ? "Hide Lyrics" : "Show Lyrics") {
                app.setLyrics(!app.lyricsOn)
            }
            .keyboardShortcut("l")
            Button("Full Screen") { app.show(.stage) }
                .keyboardShortcut("f", modifiers: [.command, .shift])
            Button("Mini Player") { app.show(.mini) }
                .keyboardShortcut("m", modifiers: [.command, .shift])
            Button("Move Desktop Lyrics") { app.editOverlayPosition() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
            Divider()
            Button(model.isPlaying ? "Pause" : "Play") { Task { await model.send(.playPause) } }
                .keyboardShortcut(.space, modifiers: [])
                .disabled(model.track == nil)
            Button("Back 5 Seconds") { Task { await model.send(.seekBy(-5)) } }
                .keyboardShortcut(.leftArrow, modifiers: [])
                .disabled(model.track == nil)
            Button("Forward 5 Seconds") { Task { await model.send(.seekBy(5)) } }
                .keyboardShortcut(.rightArrow, modifiers: [])
                .disabled(model.track == nil)
            Divider()
            Button("Show Lyrics Earlier") { lyrics.changeOffset(by: TimingOffsets.step) }
                .keyboardShortcut("]")
                .disabled(!lyrics.hasSyncedLyrics)
            Button("Show Lyrics Later") { lyrics.changeOffset(by: -TimingOffsets.step) }
                .keyboardShortcut("[")
                .disabled(!lyrics.hasSyncedLyrics)
            Button("Reset Timing") { lyrics.resetOffset() }
                .disabled(!lyrics.hasSyncedLyrics || lyrics.offset == 0)
            Divider()
            // Risk B3: the automatic match was the wrong version (live, remaster, edit…).
            Button("Choose Other Lyrics…") {
                openWindow(id: AppState.mainWindow)
                lyrics.isChoosingCandidate = true
            }
                .disabled(!lyrics.canChooseOther)
            Divider()
            // Risk F2: a reviewer without Spotify or music can still see the sync.
            Button(model.isDemoOn ? "Stop Demo" : "Play Demo") {
                Task { await model.setDemo(!model.isDemoOn) }
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])
        }
    }
}
