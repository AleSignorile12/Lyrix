import MediaPlayer
import SwiftUI

/// The first time Lyrix opens, and again from "How Lyrix Works". Only what the iPhone app has,
/// with the real buttons in it: what's done here is done.
struct OnboardingView: View {
    static let seenKey = "hasSeenOnboarding"

    enum Step: Hashable { case music, widgets, liveActivity }

    let model: IOSPlayerModel
    @Environment(\.dismiss) private var dismiss
    @State private var path: [Step]

    init(model: IOSPlayerModel) {
        self.model = model
        #if DEBUG
        // Launch with `-LVOnboardingStep 0…3` to open a page directly.
        let step = UserDefaults.standard.integer(forKey: "LVOnboardingStep")
        _path = State(initialValue: Array([Step.music, .widgets, .liveActivity].prefix(step)))
        #else
        _path = State(initialValue: [])
        #endif
    }

    var body: some View {
        NavigationStack(path: $path) {
            WelcomePage { path.append(.music) }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { Button("Skip") { dismiss() } }
                }
                .navigationDestination(for: Step.self) { step in
                    switch step {
                    case .music: MusicPage(model: model) { path.append(.widgets) }
                    case .widgets: WidgetsPage { path.append(.liveActivity) }
                    case .liveActivity:
                        LiveActivityPage(model: model, onDemo: {
                            if !model.isDemoMode { model.toggleDemo() }
                            dismiss()
                        }, onDone: { dismiss() })
                    }
                }
        }
        .tint(.white)
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled()
    }
}

// MARK: - The page all steps share

/// A picture, a title, what there is to know, and the button to go on, always at the bottom.
private struct OnboardingPage<Picture: View, Content: View, Extra: View>: View {
    let title: String
    let message: String
    let button: String
    let action: () -> Void
    @ViewBuilder let picture: Picture
    @ViewBuilder let content: Content
    @ViewBuilder let extra: Extra

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                picture.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 8) {
                    Text(title)
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text(message).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 20) { content }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 4) {
                Button(action: action) {
                    Text(button).font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .foregroundStyle(.black)
                extra
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .background(.background)
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct Hint: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol)
                .font(.title2)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 1. Welcome

private struct WelcomePage: View {
    let next: () -> Void

    var body: some View {
        OnboardingPage(
            title: "Welcome to Lyrix",
            message: "Play a song in Spotify or Apple Music. Its lyrics follow it, line by line.",
            button: "Continue", action: next
        ) {
            SingingLines()
        } content: {
            Hint(symbol: "hand.tap", title: "Tap a line", detail: "The song jumps right there.")
            Hint(symbol: "arrow.up.and.down", title: "Scroll to look around",
                 detail: "After a few seconds the lyrics go back to the line being sung.")
        } extra: { EmptyView() }
    }
}

/// The app's own lyrics, moving on by themselves.
private struct SingingLines: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var current = 1
    private let lines = WidgetSnapshot.preview.lines.map(\.text)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                Text(line)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white.opacity(index == current ? 1 : 0.4))
                    .scaleEffect(index == current || reduceMotion ? 1 : 0.88, anchor: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(20)
        .background(WidgetSnapshot.preview.accent.darkSurface, in: .rect(cornerRadius: 24, style: .continuous))
        .accessibilityHidden(true)
        .task {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                withAnimation(.easeOut(duration: 0.25)) { current = (current + 1) % lines.count }
            }
        }
    }
}

// MARK: - 2. The players

private struct MusicPage: View {
    let model: IOSPlayerModel
    let next: () -> Void

    var body: some View {
        OnboardingPage(
            title: "Connect your music",
            message: "One is enough. With both, Lyrix follows the one that’s playing.",
            button: "Continue", action: next
        ) { EmptyView() } content: {
            VStack(spacing: 0) {
                row("Spotify", detail: spotifyDetail) {
                    if model.spotifyState == .connected {
                        done("Connected")
                    } else if model.spotifyState == .connecting || model.spotifyState == .authorizing {
                        ProgressView()
                    } else {
                        Button("Connect") { model.connectSpotify() }.accessibilityLabel("Connect Spotify")
                    }
                }
                Divider().padding(.leading, 16)
                row("Apple Music", detail: appleDetail) {
                    switch model.appleMusicAccess {
                    case .authorized: done("Allowed")
                    case .notDetermined:
                        Button("Allow") { model.requestAppleMusicAccess() }.accessibilityLabel("Allow Apple Music")
                    default:
                        Button("Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                        .accessibilityLabel("Open Settings for Apple Music")
                    }
                }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .background(.fill.tertiary, in: .rect(cornerRadius: 20, style: .continuous))

            Text("Lyrix has no account and no tracking. Lyrics come from LRCLIB, a free community database: only the song’s title, artist and length are sent to find them.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } extra: { EmptyView() }
    }

    private var spotifyDetail: String {
        switch model.spotifyState {
        case .failed(let reason): reason
        case .connected: "Play a song there and it appears here."
        default: "Opens Spotify once, to ask you."
        }
    }

    private var appleDetail: String {
        switch model.appleMusicAccess {
        case .authorized: "Play a song there and it appears here."
        case .notDetermined: "iOS asks if Lyrix can see what’s playing."
        default: "Access is off. Turn on Media & Apple Music."
        }
    }

    private func row(_ name: String, detail: String, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .padding(16)
    }

    private func done(_ label: String) -> some View {
        Label(label, systemImage: "checkmark.circle.fill").font(.subheadline.weight(.semibold))
    }
}

// MARK: - 3. Widgets

private struct WidgetsPage: View {
    let next: () -> Void

    var body: some View {
        OnboardingPage(
            title: "Lyrics without opening the app",
            message: "The Synced Lyrics widget goes on with the song even when Lyrix is closed. Vinyl spins its record next to it.",
            button: "Continue", action: next
        ) {
            WidgetPicture()
        } content: {
            Hint(symbol: "arrow.clockwise", title: "Tap ↻ to catch up",
                 detail: "If you skip or move the song while Lyrix is closed, iOS doesn’t tell the widget. One tap puts it back in time.")
            Hint(symbol: "apps.iphone", title: "On the Home Screen",
                 detail: "Touch and hold an empty spot, tap Edit, Add Widget, then look for Lyrix.")
            Hint(symbol: "lock.iphone", title: "On the Lock Screen",
                 detail: "Touch and hold it, tap Customize, then tap the space under the clock.")
        } extra: { EmptyView() }
    }
}

/// The medium widget, behind the song by a line: its ↻ works.
private struct WidgetPicture: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var index = 0
    @State private var turns = 0.0
    private let song = WidgetSnapshot.preview

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(song.trackTitle).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
                    Text(song.artist).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                }
                Text(song.lines[index].text)
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .contentTransition(.opacity)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                HStack(spacing: 14) {
                    Image(systemName: "backward.fill").font(.system(size: 12, weight: .semibold))
                    Image(systemName: "pause.fill").font(.system(size: 13, weight: .bold))
                        .frame(width: 26, height: 26).background(.white.opacity(0.16), in: .circle)
                    Image(systemName: "forward.fill").font(.system(size: 12, weight: .semibold))
                    GeometryReader { bar in
                        Capsule().fill(.white.opacity(0.18))
                        Capsule().fill(.white.opacity(0.85))
                            .frame(width: bar.size.width * (0.15 + 0.22 * Double(index)))
                    }
                    .frame(height: 3)
                    Button(action: catchUp) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 13, weight: .bold))
                            .rotationEffect(.degrees(turns * 360))
                            .foregroundStyle(.black)
                            .frame(width: 26, height: 26)
                            .background(.white, in: .circle)
                            .padding(9)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .padding(-9)
                    .accessibilityLabel("Try the update button")
                }
                .foregroundStyle(.white)
                .frame(height: 26)
            }
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(song.accent.color.opacity(0.75))
                .overlay {
                    if let cover = DemoCover.png.flatMap(UIImage.init(data:)) { Image(uiImage: cover).resizable().scaledToFill() }
                }
                .frame(width: 92, height: 92)
                .clipShape(.rect(cornerRadius: 11, style: .continuous))
        }
        .padding(16)
        .frame(maxWidth: 364)
        .frame(height: 164)
        .background(song.accent.darkSurface, in: .rect(cornerRadius: 24, style: .continuous))
        .dynamicTypeSize(.large)  // a picture of a widget, not text to read
        .accessibilityElement(children: .contain)
    }

    private func catchUp() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.5)) { turns += 1 }
        withAnimation(.easeOut(duration: 0.25)) { index = (index + 1) % song.lines.count }
    }
}

// MARK: - 4. Live Activity

private struct LiveActivityPage: View {
    @Bindable var model: IOSPlayerModel
    let onDemo: () -> Void
    let onDone: () -> Void

    var body: some View {
        OnboardingPage(
            title: "The song stays in sight",
            message: "Leave Lyrix while a song plays: it stays on the Lock Screen, and in the Dynamic Island if your iPhone has one.",
            button: "Start", action: onDone
        ) {
            IslandPicture()
        } content: {
            Toggle(isOn: $model.showsLiveActivity) {
                Text("Live Activity").font(.headline)
                Text("Also in the ⋯ menu, next to the song.").font(.subheadline).foregroundStyle(.secondary)
            }
            .tint(.green)
            Hint(symbol: "moon.zzz", title: "The lines stop after about 30 seconds",
                 detail: "Then iOS puts Lyrix to sleep, and the song’s title and time remain. For the words, use the widget.")
        } extra: {
            Button("Try Demo Song", action: onDemo)
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
        }
    }
}

/// The top of an iPhone with the record in its island.
private struct IslandPicture: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let song = WidgetSnapshot.preview

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                record(24)
                Spacer()
                Image(systemName: "waveform").foregroundStyle(song.accent.color)
            }
            .padding(.horizontal, 10)
            .frame(width: 210, height: 37)
            .background(.black, in: .capsule)
            HStack(spacing: 12) {
                record(46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.trackTitle).font(.system(size: 15, weight: .semibold))
                    Text(song.lines[2].text).font(.system(size: 13)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(song.accent.darkSurface, in: .rect(cornerRadius: 22, style: .continuous))
        }
        .foregroundStyle(.white)
        .padding(16)
        .frame(maxWidth: 364)
        .background(.fill.tertiary, in: .rect(cornerRadius: 32, style: .continuous))
        .dynamicTypeSize(.large)
        .accessibilityHidden(true)
    }

    private func record(_ size: CGFloat) -> some View {
        TimelineView(.animation(paused: reduceMotion)) { time in
            ZStack {
                Circle().fill(Color(red: 0.08, green: 0.08, blue: 0.09))
                    .overlay(Circle().strokeBorder(.white.opacity(0.2), lineWidth: 1))
                Group {
                    if let cover = DemoCover.png.flatMap(UIImage.init(data:)) { Image(uiImage: cover).resizable().scaledToFill() }
                }
                .frame(width: size * 0.62, height: size * 0.62)
                .clipShape(.circle)
                Circle().fill(.black).frame(width: size * 0.12)
            }
            .rotationEffect(.degrees(time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 6) * 60))
        }
        .frame(width: size, height: size)
    }
}
