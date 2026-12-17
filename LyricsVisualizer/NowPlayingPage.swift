import SwiftUI

/// The song on the left, its lyrics on the right, and what you'd want to fix about this
/// song (timing, wrong lyrics) right under them.
struct NowPlayingPage: View {
    let app: AppState

    var body: some View {
        let model = app.model
        if let kind = needsAccess {
            AccessPrompt(model: model, kind: kind)
        } else if let track = model.track {
            HStack(spacing: PageSpacing.gap) {
                SongColumn(app: app, track: track).frame(width: 260)
                VStack(spacing: 12) {
                    LyricsPanel(app: app)
                    LyricsBar(app: app)
                }
            }
            .padding(PageSpacing.gap)
        } else {
            ContentUnavailableView {
                Label("Play something in Spotify or Apple Music", systemImage: "music.note")
            } description: {
                Text("The lyrics start with the song. No music at hand? Try the built-in demo.")
            } actions: {
                Button("Play Demo") { Task { await model.setDemo(true) } }
            }
        }
    }

    /// A running player we haven't been allowed to read yet (risk A1).
    private var needsAccess: PlayerKind? {
        let model = app.model
        guard model.activeKind == nil, !model.isDemoOn else { return nil }
        return PlayerKind.realPlayers.first { model.permission[$0] == .notAsked || model.permission[$0] == .denied }
    }
}

private struct SongColumn: View {
    let app: AppState
    let track: TrackInfo

    var body: some View {
        let model = app.model
        VStack(alignment: .leading, spacing: 0) {
            GeometryReader { proxy in
                let side = min(proxy.size.width, proxy.size.height)
                ArtworkView(image: model.artwork, color: model.coverColor?.color, size: side, radius: 8)
            }
            .frame(maxHeight: 260)
            Text(track.title)
                .font(.title2.weight(.semibold))
                .lineLimit(2)
                .padding(.top, 16)
                .help(track.title)
            Text(track.artist)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.top, 2)
            SeekBar(model: model, duration: track.duration)
                .padding(.top, 12)
            PlayerControls(model: model)
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
            VolumeSlider(model: model)
                .padding(.top, 10)
            Spacer(minLength: 16)
            Text("Show lyrics").font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                mode(.stage, "arrow.up.left.and.arrow.down.right", "Fills the whole screen. Esc to leave.")
                mode(.mini, "pip", "A small window that stays above the others.")
                mode(.overlay, "menubar.dock.rectangle", "Just the words, over the desktop and your apps.")
            }
            .padding(.top, 6)
        }
        .tint(.primary)
    }

    private func mode(_ mode: AppState.DisplayMode, _ symbol: String, _ help: String) -> some View {
        ShowLyricsToggle(app: app, mode: mode) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium)).frame(height: 18)
                Text(mode.title).font(.caption).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }
        .toggleStyle(ModeButtonStyle())
        .help(help)
    }
}

/// A button that stays filled while its mode is showing.
private struct ModeButtonStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            configuration.label
                .frame(height: 52)
                .foregroundStyle(configuration.isOn ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
                .background(configuration.isOn ? AnyShapeStyle(.primary) : AnyShapeStyle(.quaternary),
                            in: .rect(cornerRadius: 10, style: .continuous))
                .contentShape(.rect)
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

/// The lyrics on the cover's colour, as on the full screen. Click a line to jump there.
private struct LyricsPanel: View {
    let app: AppState

    var body: some View {
        let model = app.model
        let lyrics = app.lyrics
        let palette = app.stagePalette(.album)
        Group {
            switch lyrics.state {
            case .synced(let synced):
                if let words = lyrics.words {
                    LyricsView(lyrics: synced, words: words, clock: model.clock, offset: lyrics.totalOffset,
                               style: .init(fontSize: 24, typeface: .helvetica, palette: palette, margin: 28)) { seconds in
                        Task { await model.send(.seek(seconds)) }
                    }
                    .id(synced)
                    // Lines fade in and out at the panel's edges instead of being cut in half.
                    .mask {
                        LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.07),
                                               .init(color: .black, location: 0.93), .init(color: .clear, location: 1)],
                                       startPoint: .top, endPoint: .bottom)
                    }
                }
            case .plain(let text):
                ScrollView {
                    Text(text).font(.title3).lineSpacing(6).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(28)
                }
            case .loading, .idle:
                message("Looking for the lyrics…")
            case .instrumental:
                message("Instrumental", "This song has no words.")
            case .notFound:
                message("No lyrics found for this song", "If you have them as an .lrc file, drop it here.")
            case .unsupported(let reason):
                message("No lyrics for this one", reason)
            case .failed(let reason):
                message("Couldn't get the lyrics", reason) {
                    Button("Try Again") { lyrics.follow(model.track, force: true) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(palette.ink.color)
        .environment(\.colorScheme, palette.isDark ? .dark : .light)
        .background(palette.field.color)
        .clipShape(.rect(cornerRadius: 12, style: .continuous))
        .animation(.easeInOut(duration: 0.4), value: palette)
    }

    private func message(_ title: String, _ detail: String = "",
                         @ViewBuilder action: () -> some View = { EmptyView() }) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Typeface.helvetica.font(size: 24))
            if !detail.isEmpty { Text(detail).font(.title3) }
            action().padding(.top, 8)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// Under the lyrics: how they're timed, and the two fixes for this song.
private struct LyricsBar: View {
    let app: AppState

    var body: some View {
        let lyrics = app.lyrics
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(timing).lineLimit(1)
                if let origin {
                    Text(origin).font(.caption).foregroundStyle(.secondary).lineLimit(1).help(origin)
                }
            }
            Spacer(minLength: 0)
            if lyrics.hasSyncedLyrics { TimingControl(lyrics: lyrics) }
            Menu("Lyrics…") {
                Button("Choose Other Lyrics…") { lyrics.isChoosingCandidate = true }
                    .disabled(!lyrics.canChooseOther)
                Button("Open Lyrics File…") { lyrics.isChoosingFile = true }
            }
            .fixedSize()
        }
        .controlSize(.large)  // same height and bottom edge as the Show lyrics buttons
        .frame(height: 28)
    }

    /// A warning about these lyrics if there is one, else where they came from.
    private var origin: String? {
        if let note = app.lyrics.note { return note }
        return switch app.lyrics.source {
        case "": nil
        case "cache": "Saved on this Mac"
        case "demo": "Demo song"
        case let source: "From \(source)"
        }
    }

    private var timing: String {
        switch app.lyrics.state {
        case .synced: app.syncLabel ?? "Synced"
        case .plain: "Not timed: these lyrics can't follow the song"
        case .loading, .idle: "Looking…"
        case .instrumental: "Instrumental"
        case .notFound, .unsupported, .failed: "No lyrics"
        }
    }
}

/// Moves this song's lyrics earlier or later, a tenth of a second at a time.
private struct TimingControl: View {
    let lyrics: LyricsStore

    var body: some View {
        HStack(spacing: 4) {
            Button { lyrics.changeOffset(by: -TimingOffsets.step) } label: { icon("Later", "minus") }
                .help("Show this song's lyrics 0.1 s later (⌘[)")
            Button(label) { lyrics.resetOffset() }
                .monospacedDigit()
                .help("This song's timing. Click to reset.")
                .accessibilityLabel("Timing of this song: \(label)")
                .accessibilityHint("Resets it.")
            Button { lyrics.changeOffset(by: TimingOffsets.step) } label: { icon("Earlier", "plus") }
                .help("Show this song's lyrics 0.1 s earlier (⌘])")
        }
        .buttonStyle(.bordered)
    }

    /// Both the same size: the bare symbols make a flat button and a tall one.
    private func icon(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol).labelStyle(.iconOnly).frame(width: 14, height: 16)
    }

    private var label: String {
        if abs(lyrics.offset) < 0.01 { return "On time" }
        return String(format: "%.1f s %@", abs(lyrics.offset), lyrics.offset > 0 ? "earlier" : "later")
    }
}

/// Asks for Automation access in context, not at launch (HIG Privacy).
struct AccessPrompt: View {
    let model: PlayerModel
    let kind: PlayerKind

    var body: some View {
        let denied = model.permission[kind] == .denied
        ContentUnavailableView {
            Label(denied ? "Access to \(kind.rawValue) is off" : "Follow \(kind.rawValue)", systemImage: "lock.open")
        } description: {
            Text(denied
                 ? "Turn on LyricsVisualizer for \(kind.rawValue) in System Settings → Privacy & Security → Automation."
                 : "LyricsVisualizer reads the song playing in \(kind.rawValue) to show its lyrics in time. macOS will ask you once.")
        } actions: {
            if denied {
                Button("Open System Settings") { model.openAutomationSettings() }
            } else {
                Button("Allow Access…") { Task { await model.requestAccess(to: kind) } }
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}
