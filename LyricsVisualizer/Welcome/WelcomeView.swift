import SwiftUI

/// The welcome window: opens by itself the first time, then from the Help menu or the menu bar item.
/// A window rather than a sheet, so the full screen, mini player and desktop lyrics can be
/// tried from here with the window still open.
struct WelcomeView: View {
    static let window = "welcome"
    static let seenKey = "hasSeenWelcome"

    enum Step: Int, CaseIterable { case welcome, players, places, timing, widgets }

    let app: AppState
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(Self.seenKey) private var hasSeen = false
    /// Debug: launch with `-LVWelcomeStep 0…4` to open a page directly.
    @State private var step = Step(rawValue: UserDefaults.standard.integer(forKey: "LVWelcomeStep")) ?? .welcome
    /// The demo was started from here, so it stops with this window.
    @State private var startedDemo = false

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch step {
                case .welcome: WelcomePage()
                case .players: PlayersPage(model: app.model)
                case .places: PlacesPage(app: app, show: show)
                case .timing: TimingPage(app: app)
                case .widgets: WidgetsPage()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .id(step)
            .transition(.opacity)
            Divider()
            bar
        }
        .frame(width: 720, height: 510)
        .onDisappear {
            hasSeen = true
            guard startedDemo else { return }
            app.setLyrics(false)
            Task { await app.model.setDemo(false) }
        }
    }

    private var bar: some View {
        ZStack {
            HStack(spacing: 7) {
                ForEach(Step.allCases, id: \.self) { one in
                    Circle().fill(.primary.opacity(one == step ? 0.8 : 0.2)).frame(width: 7, height: 7)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count)")
            HStack {
                if step != .welcome { Button("Back") { go(-1) } }
                Spacer()
                if step == .widgets {
                    Button("Start") { dismissWindow(id: Self.window) }.keyboardShortcut(.defaultAction)
                } else {
                    Button("Continue") { go(1) }.keyboardShortcut(.defaultAction)
                }
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private func go(_ by: Int) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { step = Step(rawValue: step.rawValue + by) ?? step }
    }

    /// Shows the lyrics there for real, with the demo song if nothing is playing.
    private func show(_ mode: AppState.DisplayMode) {
        if app.isShowing(mode) { return app.setLyrics(false) }
        Task {
            if app.model.track == nil, !app.model.isDemoOn {
                startedDemo = true
                await app.model.setDemo(true)
            }
            app.show(mode)
        }
    }
}

// MARK: - Shared pieces

private struct Heading: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            Text(detail).font(.title3).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct Hint: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title2).frame(width: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private enum Sample {
    static let song = WidgetSnapshot.preview
    static let field = song.accent.darkSurface
    static let lit = Color(red: 1, green: 0.62, blue: 0.50)
}

/// A line whose words light up one after the other, over and over.
private struct SingingLine: View {
    let text: String
    let font: Font
    var secondsPerWord = 0.45
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let words = text.split(separator: " ").map(String.init)
        TimelineView(.periodic(from: .now, by: 0.05)) { time in
            let loop = Double(words.count + 3) * secondsPerWord
            let sung = reduceMotion ? 3 : time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: loop) / secondsPerWord
            words.enumerated().reduce(Text("")) { line, word in
                let isLit = Double(word.offset) < sung
                return Text("\(line)\(Text(word.element + (word.offset < words.count - 1 ? " " : "")).foregroundStyle(isLit ? Sample.lit : .white.opacity(0.45)))")
            }
            .font(font)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - 1. Welcome

private struct WelcomePage: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            SingingLine(text: "Words light up as the melody moves", font: Typeface.standard.font(size: 54))
                .lineSpacing(-6)
                .padding(.horizontal, 36)
                .padding(.top, 20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 250)
                .background(Sample.field, ignoresSafeAreaEdges: .top)
            VStack(alignment: .leading, spacing: 20) {
                Heading(title: "Welcome to Lyrix",
                        detail: "Play a song in Spotify or Apple Music. Its lyrics follow it, word by word.")
                Hint(symbol: "cursorarrow.click", title: "Click a line to jump there",
                     detail: "The song’s controls are next to the lyrics, or use ← and → to move 5 seconds.")
            }
            .padding(.horizontal, 36)
        }
    }
}

// MARK: - 2. Players

private struct PlayersPage: View {
    let model: PlayerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Heading(title: "Let Lyrix see the song",
                    detail: "Open the player you use, then allow access. macOS asks once for each.")
            Form {
                Section {
                    ForEach(PlayerKind.realPlayers) { PlayerRow(model: model, kind: $0, offersToOpen: true) }
                } footer: {
                    Text("Lyrix has no account and no tracking. Lyrics come from LRCLIB, a free community database: only the song’s title, artist and length are sent to find them.")
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .scrollContentBackground(.hidden)
            .padding(.horizontal, -20)  // the form brings its own margins
        }
        .padding(.horizontal, 36)
        .padding(.top, 16)
    }
}

// MARK: - 3. Full screen, mini player, desktop

private struct PlacesPage: View {
    let app: AppState
    let show: (AppState.DisplayMode) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Heading(title: "Three places for the lyrics",
                    detail: "Click one to try it, with a demo song if nothing is playing. Click again to close it.")
            HStack(alignment: .top, spacing: 16) {
                place(.stage, "⇧⌘F", "Fills the screen. Esc to leave.")
                place(.mini, "⇧⌘M", "A small window above the others.")
                place(.overlay, "⌘L to show or hide", "Just the words, over every app. Clicks go through them.")
            }
            VStack(alignment: .leading, spacing: 16) {
                Hint(symbol: "paintpalette", title: "Make them yours",
                     detail: "Typefaces, colors and backgrounds are on the Full Screen and Desktop pages of the main window.")
                Hint(symbol: "arrow.up.and.down.and.arrow.left.and.right", title: "Move the desktop lyrics",
                     detail: "Press ⇧⌘E, then drag them where you like.")
            }
        }
        .padding(.horizontal, 36)
        .padding(.top, 16)
    }

    private func place(_ mode: AppState.DisplayMode, _ keys: String, _ detail: String) -> some View {
        let isOn = app.isShowing(mode)
        return Button { show(mode) } label: {
            VStack(alignment: .leading, spacing: 8) {
                PlacePicture(mode: mode)
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator), lineWidth: isOn ? 3 : 1)
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text(mode.title).font(.headline)
                    Text(keys).foregroundStyle(.secondary)
                    Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.top, 2)
                }
                .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .contentShape(.rect)
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A Mac's screen with the lyrics where this mode puts them.
private struct PlacePicture: View {
    let mode: AppState.DisplayMode

    var body: some View {
        ZStack {
            if mode == .stage {
                Sample.field
                VStack(alignment: .leading, spacing: 0) {
                    Text("Words").foregroundStyle(Sample.lit)
                    Text("light up").foregroundStyle(.white.opacity(0.45))
                }
                .font(Typeface.standard.font(size: 30))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 16)
            } else {
                Color(red: 0.36, green: 0.43, blue: 0.47)
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.white.opacity(0.9))
                    .frame(width: 128, height: 78)
                    .offset(x: -14, y: -8)
                if mode == .mini {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Words").foregroundStyle(Sample.lit)
                        Text("light up").foregroundStyle(.white.opacity(0.6))
                    }
                    .font(.system(size: 12, weight: .bold))
                    .padding(8)
                    .frame(width: 78, height: 50, alignment: .leading)
                    .background(Sample.field, in: .rect(cornerRadius: 6, style: .continuous))
                    .shadow(color: .black.opacity(0.3), radius: 5, y: 2)
                    .offset(x: 50, y: 26)
                } else {
                    Text("\(Text("Words light").foregroundStyle(Sample.lit)) up as the")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(.black.opacity(0.85), in: .rect(cornerRadius: 7, style: .continuous))
                        .offset(y: 34)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 128)
        .clipShape(.rect(cornerRadius: 10, style: .continuous))
        .accessibilityHidden(true)
    }
}

// MARK: - 4. Timing

private struct TimingPage: View {
    let app: AppState

    var body: some View {
        @Bindable var voice = app.voice
        VStack(alignment: .leading, spacing: 20) {
            Heading(title: "Words in time with the voice",
                    detail: "Most lyrics only say when a line starts. Lyrix works out the words, and can listen to get them right.")
            Form {
                Toggle(isOn: $voice.isOn) {
                    Text("Follow the singer")
                    Text("Lyrix hears Spotify or Music on this Mac, never the microphone, to catch when the singer sings and pauses. macOS asks for permission. No sound is recorded or sent.")
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .scrollContentBackground(.hidden)
            .frame(height: 104)
            .padding(.horizontal, -20)
            VStack(alignment: .leading, spacing: 16) {
                Hint(symbol: "plusminus", title: "A song is early or late",
                     detail: "Use − and + under its lyrics, or ⌘[ and ⌘]. Lyrix remembers it for that song.")
                Hint(symbol: "text.magnifyingglass", title: "The words are wrong",
                     detail: "Lyrics → Choose Other Lyrics… lists the other versions. You can also drop your own .lrc file on the lyrics.")
            }
        }
        .padding(.horizontal, 36)
        .padding(.top, 16)
    }
}

// MARK: - 5. Widgets

private struct WidgetsPage: View {
    @AppStorage(Pref.showMenuBarItem) private var showMenuBarItem = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 18) {
                lyrics
                record
            }
            .frame(maxWidth: .infinity)
            .frame(height: 196)
            .background(Color(red: 0.36, green: 0.43, blue: 0.47), in: .rect(cornerRadius: 12, style: .continuous))
            .accessibilityHidden(true)
            Heading(title: "On your desktop, all day",
                    detail: "Two widgets, Synced Lyrics and Vinyl, follow the song while Lyrix is open, even with its window closed.")
            Hint(symbol: "plus.square.on.square", title: "Add them",
                 detail: "Control-click the desktop, choose Edit Widgets…, then look for Lyrix.")
            Toggle(isOn: $showMenuBarItem) {
                Text("Show in menu bar")
                Text("Show or hide the lyrics and control playback without opening the window.").foregroundStyle(.secondary)
            }
            .padding(.leading, 44)
        }
        .padding(.horizontal, 36)
        .padding(.top, 8)
    }

    private var lyrics: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(Sample.song.trackTitle.uppercased()) – \(Sample.song.artist)")
                .font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.75))
            Spacer(minLength: 0)
            Text(Sample.song.lines[2].text).font(.system(size: 16.5, weight: .heavy)).foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            Text(Sample.song.lines[3].text).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            Spacer(minLength: 0)
            HStack(spacing: 12) {
                Image(systemName: "backward.fill").font(.system(size: 11))
                Image(systemName: "pause.fill").font(.system(size: 12, weight: .bold))
                    .frame(width: 22, height: 22).background(.white.opacity(0.16), in: .circle)
                Image(systemName: "forward.fill").font(.system(size: 11))
                Capsule().fill(.white.opacity(0.3)).frame(height: 3)
            }
            .foregroundStyle(.white)
        }
        .padding(16)
        .frame(width: 290, height: 148)
        .background(Sample.field, in: .rect(cornerRadius: 22, style: .continuous))
    }

    private var record: some View {
        ZStack {
            Circle().fill(Color(red: 0.07, green: 0.07, blue: 0.08))
            ForEach([6.0, 13, 20], id: \.self) { Circle().strokeBorder(.white.opacity(0.08), lineWidth: 1).padding($0) }
            if let cover = DemoCover.png.flatMap(NSImage.init(data:)) {
                Image(nsImage: cover).resizable().scaledToFill().frame(width: 74, height: 74).clipShape(.circle)
            }
            Circle().fill(.black).frame(width: 8)
        }
        .padding(8)
        .frame(width: 148, height: 148)
        .background(Sample.field, in: .rect(cornerRadius: 22, style: .continuous))
    }
}
