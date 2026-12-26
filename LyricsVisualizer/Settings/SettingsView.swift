import SwiftUI

/// ⌘,: what you set once. How the lyrics look is on the Full Screen and Desktop pages,
/// and this song's own timing is under its lyrics.
struct SettingsView: View {
    let app: AppState

    var body: some View {
        TabView {
            Tab("Players", systemImage: "music.note.list") { PlayerSettings(model: app.model) }
            Tab("Timing", systemImage: "metronome") { TimingSettings(app: app) }
            Tab("General", systemImage: "gearshape") { GeneralSettings() }
            Tab("Shortcuts", systemImage: "keyboard") { ShortcutsSettings() }
            Tab("About", systemImage: "info.circle") { AboutSettings() }
        }
        .frame(width: 540, height: 400)
    }
}

private struct PlayerSettings: View {
    @Bindable var model: PlayerModel

    var body: some View {
        Form {
            Section {
                Picker("Follow", selection: $model.choice) {
                    ForEach(PlayerModel.Choice.allCases) { Text($0.rawValue).tag($0) }
                }
                .disabled(model.isDemoOn)
            } footer: {
                Text("Auto follows whichever app is playing.")
            }
            Section {
                ForEach(PlayerKind.realPlayers) { PlayerRow(model: model, kind: $0) }
            }
            Section {
                Toggle(isOn: Binding(get: { model.isDemoOn }, set: { on in Task { await model.setDemo(on) } })) {
                    Text("Demo song")
                    Text("An original song built in, to try the app without a player.")
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// Also in the welcome window, where a closed player can be opened to give it access.
struct PlayerRow: View {
    let model: PlayerModel
    let kind: PlayerKind
    var offersToOpen = false

    var body: some View {
        let status = model.permission[kind]
        LabeledContent {
            switch status {
            case .notAsked:
                Button("Allow Access…") { Task { await model.requestAccess(to: kind) } }
            case .denied:
                Button("Open System Settings") { model.openAutomationSettings() }
            case .granted:
                Label(model.activeKind == kind ? "Following" : "Allowed", systemImage: "checkmark.circle.fill")
            case .notRunning, nil:
                if offersToOpen, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: kind.bundleID) {
                    Button("Open") { NSWorkspace.shared.open(app) }
                } else {
                    Text(offersToOpen ? "Not installed" : "Not running")
                }
            case .other(let code):
                Text("Can't check access (error \(code))")
            }
        } label: {
            Text(kind == .music ? "Apple Music" : kind.rawValue)
            if status == .notAsked { Text("Needs your permission to see what's playing.") }
            if status == .denied { Text("Access is off in Privacy & Security → Automation.") }
        }
    }
}

private struct TimingSettings: View {
    let app: AppState

    var body: some View {
        @Bindable var lyrics = app.lyrics
        @Bindable var voice = app.voice
        Form {
            Section {
                Toggle(isOn: $voice.isOn) {
                    Text("Follow the singer")
                    Text(voiceDetail)
                }
            } footer: {
                Text("Most lyrics only say when each line starts. The app listens to Spotify or Music on this Mac to hear when the singer sings and pauses, and gets better once a line has been heard. No sound is recorded or sent; only the times are saved, on this Mac.")
            }
            Section {
                Slider(value: $lyrics.globalOffset.rounded(to: 0.01), in: LyricsStore.globalOffsetRange) {
                    Text("All songs")
                    Text(offsetLabel)
                } minimumValueLabel: { Text("Later").font(.caption) }
                  maximumValueLabel: { Text("Earlier").font(.caption) }
                Button("Reset") { lyrics.globalOffset = 0 }.disabled(lyrics.globalOffset == 0)
            } footer: {
                Text("If words always light up late, for example over Bluetooth, move them earlier. To fix one song, use − and + under its lyrics.")
            }
        }
        .formStyle(.grouped)
    }

    private var offsetLabel: String {
        let ms = Int((app.lyrics.globalOffset * 1000).rounded())
        return ms == 0 ? "On time" : "\(abs(ms)) ms \(ms > 0 ? "earlier" : "later")"
    }

    private var voiceDetail: String {
        switch app.voice.status {
        case .off: "Off: pauses inside a line are guessed."
        case .waiting: "Waiting for a song with synced lyrics."
        case .listening: "Listening to this song."
        case .notNeeded: "Not needed: this song has real word times."
        case .failed(let reason): reason
        }
    }
}

private struct GeneralSettings: View {
    @AppStorage(Pref.showMenuBarItem) private var showMenuBarItem = false

    var body: some View {
        Form {
            Toggle(isOn: $showMenuBarItem) {
                Text("Show in menu bar")
                Text("Show or hide the lyrics and control playback without opening the window.")
            }
        }
        .formStyle(.grouped)
    }
}

private struct ShortcutsSettings: View {
    private let shortcuts: [(String, String)] = [
        ("Now Playing · Full Screen · Desktop", "⌘1 – ⌘3"),
        ("Show or hide lyrics", "⌘L"),
        ("Full Screen / Mini Player", "⇧⌘F / ⇧⌘M"),
        ("Move the desktop lyrics", "⇧⌘E"),
        ("Show lyrics earlier / later", "⌘] / ⌘["),
        ("Bigger / smaller text", "⌘+ / ⌘−"),
        ("Open lyrics file", "⌘O"),
        ("Play or stop the demo", "⇧⌘D"),
        ("Leave full screen", "Esc"),
    ]

    var body: some View {
        Form {
            ForEach(shortcuts, id: \.0) { name, keys in
                LabeledContent(name) { Text(keys).monospaced().foregroundStyle(.secondary) }
            }
        }
        .formStyle(.grouped)
    }
}

private struct AboutSettings: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
            Text("Lyrix").font(.title2.bold())
            Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")")
                .foregroundStyle(.secondary)
            Text("Lyrics from LRCLIB (lrclib.net), a free community database. Only the song's title, artist and length are sent to find them. Spotify album art is loaded from Spotify's image server. No account, no tracking.")
                .multilineTextAlignment(.center)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 400)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
