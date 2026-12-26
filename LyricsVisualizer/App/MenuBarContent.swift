import SwiftUI

/// The opt-in menu bar item: a plain menu, not a popover (brief §2).
struct MenuBarContent: View {
    let app: AppState
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let model = app.model
        if let track = model.track {
            Text(track.title)
            if !track.artist.isEmpty { Text(track.artist) }
        } else {
            Text("Nothing playing")
        }
        Divider()
        Button("Show Now Playing Window") { app.showNowPlaying() }
        Toggle("Show Lyrics", isOn: Binding(get: { app.lyricsOn },
                                            set: { app.setLyrics($0) }))
        Picker("Show As", selection: Binding(get: { app.displayMode },
                                             set: { app.show($0) })) {
            ForEach(AppState.DisplayMode.allCases) { Text($0.title).tag($0) }
        }
        Button("Move Desktop Lyrics") { app.editOverlayPosition() }
        Divider()
        Button(model.isPlaying ? "Pause" : "Play") { Task { await model.send(.playPause) } }
            .disabled(model.activeKind == nil)
        Button("Next Track") { Task { await model.send(.nextTrack) } }
            .disabled(model.activeKind == nil)
        Divider()
        Button("Welcome to Lyrix") {
            openWindow(id: WelcomeView.window)
            NSApp.activate()
        }
        Button("Settings…") {
            openSettings()
            NSApp.activate()
        }
        Divider()
        Button("Quit Lyrix") { NSApp.terminate(nil) }
    }
}
