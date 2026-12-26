import SwiftUI

struct IOSContentView: View {
    let model: IOSPlayerModel
    @AppStorage(OnboardingView.seenKey) private var hasSeenOnboarding = false

    private var backdrop: Color {
        let c = model.accent
        return Color(red: c.r * 0.22 + 0.05, green: c.g * 0.22 + 0.05, blue: c.b * 0.22 + 0.06)
    }

    var body: some View {
        ZStack {
            backdrop.ignoresSafeArea()
            LinearGradient(
                colors: [model.accent.color.opacity(0.24), .black.opacity(0.62)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 14) {
                SourceBar(model: model)
                if model.hasTrack {
                    NowPlayingHeader(model: model)
                    LyricsArea(model: model)
                    TransportBar(model: model)
                } else {
                    NothingPlayingView(model: model)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
        .animation(.easeOut(duration: 0.25), value: model.accent)
        .preferredColorScheme(.dark)
        .sheet(isPresented: Binding(get: { !hasSeenOnboarding }, set: { hasSeenOnboarding = !$0 }), onDismiss: {
            if model.appleMusicAccess == .notDetermined, model.spotifyState != .connected { model.requestAppleMusicAccess() }
        }) { OnboardingView(model: model) }
    }
}

/// Opens the welcome again.
private struct HowItWorksButton: View {
    @AppStorage(OnboardingView.seenKey) private var hasSeenOnboarding = true

    var body: some View {
        Button("How Lyrix Works", systemImage: "questionmark.circle") { hasSeenOnboarding = false }
    }
}

/// Apple Music or Spotify, and the demo song. Choosing never leaves the app.
private struct SourceBar: View {
    let model: IOSPlayerModel

    var body: some View {
        HStack(spacing: 10) {
            Picker("Music Source", selection: Binding(
                get: { model.activeSource },
                set: { model.selectProvider($0) }
            )) {
                Text("Spotify").tag(IOSPlayerModel.ActiveSource.spotify)
                Text("Apple Music").tag(IOSPlayerModel.ActiveSource.appleMusic)
            }
            .pickerStyle(.segmented)

            Button(model.isDemoMode ? "Live" : "Demo") { model.toggleDemo() }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.white.opacity(model.isDemoMode ? 0.28 : 0.14), in: Capsule())
                .foregroundStyle(.white)
        }
    }
}

private struct NowPlayingHeader: View {
    @Bindable var model: IOSPlayerModel

    var body: some View {
        HStack(spacing: 12) {
            SpinningVinylArtwork(image: model.artwork, accent: model.accent.color, isPlaying: model.isPlaying)
                .frame(width: 54, height: 54)

            VStack(alignment: .leading, spacing: 2) {
                Text(model.title)
                    .font(.headline)
                    .foregroundStyle(.white)
                Text("\(model.artist) — \(model.activeSource.rawValue)")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.72))
            }
            .lineLimit(1)

            Spacer(minLength: 0)

            Menu {
                Toggle("Live Activity", systemImage: "platter.filled.top.iphone", isOn: $model.showsLiveActivity)
                if !model.isDemoMode {
                    Button("Open \(model.activeSource.rawValue)", systemImage: "arrow.up.forward.app") {
                        model.openProviderApp()
                    }
                }
                HowItWorksButton()
            } label: {
                Image(systemName: "ellipsis")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.14), in: Circle())
            }
            .accessibilityLabel("More")
        }
        .padding(.vertical, 4)
    }
}

private struct LyricsArea: View {
    let model: IOSPlayerModel

    var body: some View {
        Group {
            if model.isLoadingLyrics {
                VStack(spacing: 10) {
                    ProgressView().tint(.white)
                    Text("Finding synced lyrics…")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.72))
                }
            } else if model.lines.isEmpty {
                VStack(spacing: 10) {
                    Text(model.title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    Text("No synced lyrics found for this track.")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.72))
                }
            } else {
                LyricsList(model: model)
                    .id(model.title + model.artist)  // a new song starts from the top
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The lines, following the song. Scrolling by hand stops that for a few seconds, so the list
/// doesn't pull back while you read or look for a line to tap.
private struct LyricsList: View {
    let model: IOSPlayerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isBrowsing = false
    @State private var resume: Task<Void, Never>?

    var body: some View {
        let active = model.currentLine
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(model.lines.enumerated()), id: \.offset) { index, line in
                        let isCurrent = index == active
                        Button {
                            isBrowsing = false
                            model.seek(to: line.time)
                        } label: {
                            // One size for all, scaled: the line taking over never moves the others.
                            Text(line.text)
                                .font(.system(size: 28, weight: .bold))
                                .multilineTextAlignment(.leading)
                                .foregroundStyle(.white.opacity(isCurrent ? 1 : 0.4))
                                .scaleEffect(isCurrent || reduceMotion ? 1 : 0.88, anchor: .leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 8)
                                .contentShape(.rect)
                        }
                        .buttonStyle(PressedLine())
                        .id(index)
                    }
                }
                .animation(.easeOut(duration: 0.25), value: active)
                .padding(.vertical, 160)
            }
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: 0.08),
                        .init(color: .black, location: 0.90),
                        .init(color: .clear, location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            }
            .onScrollPhaseChange { _, phase in
                switch phase {
                case .tracking, .interacting:
                    resume?.cancel()
                    isBrowsing = true
                case .idle where isBrowsing:
                    resume?.cancel()
                    resume = Task {
                        try? await Task.sleep(for: .seconds(3))
                        if !Task.isCancelled { isBrowsing = false }
                    }
                default: break
                }
            }
            .onAppear { proxy.scrollTo(active ?? 0, anchor: .center) }
            .onChange(of: active) { follow(proxy) }
            .onChange(of: isBrowsing) { follow(proxy) }
        }
    }

    private func follow(_ proxy: ScrollViewProxy) {
        guard !isBrowsing else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.35)) {
            proxy.scrollTo(model.currentLine ?? 0, anchor: .center)
        }
    }
}

private struct PressedLine: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}

private struct TransportBar: View {
    let model: IOSPlayerModel
    /// Where the finger is on the bar: the song moves only when it lifts.
    @State private var dragged: Double?

    var body: some View {
        let shown = dragged ?? model.position
        VStack(spacing: 8) {
            if model.duration > 0 {
                VStack(spacing: 4) {
                    Slider(
                        value: Binding(get: { shown }, set: { dragged = $0 }),
                        in: 0...max(model.duration, 1)
                    ) { editing in
                        if !editing, let target = dragged {
                            model.seek(to: target)
                            dragged = nil
                        }
                    }
                    .tint(.white)
                    .accessibilityLabel("Song position")
                    .accessibilityValue(formatTime(shown))

                    HStack {
                        Text(formatTime(shown))
                        Spacer()
                        Text("-\(formatTime(max(0, model.duration - shown)))")
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.72))
                }
            }

            HStack(spacing: 30) {
                button("backward.fill", "Previous", size: 24) { model.previousTrack() }
                button(model.isPlaying ? "pause.circle.fill" : "play.circle.fill",
                       model.isPlaying ? "Pause" : "Play", size: 54) { model.playPause() }
                button("forward.fill", "Next", size: 24) { model.nextTrack() }
            }
            .padding(.bottom, 4)
        }
    }

    private func button(_ symbol: String, _ label: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size))
                .foregroundStyle(.white)
                .frame(width: 60, height: 60)
                .contentShape(.rect)
        }
        .buttonStyle(PressedControl())
        .accessibilityLabel(label)
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

private struct PressedControl: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Nothing playing: says why, and offers the one thing that helps.
private struct NothingPlayingView: View {
    let model: IOSPlayerModel

    private var isSpotify: Bool { model.activeSource == .spotify }
    private var isBusy: Bool { model.spotifyState == .connecting || model.spotifyState == .authorizing }

    private var message: String {
        guard isSpotify else {
            return model.appleMusicDenied
                ? "Lyrix can't see what Apple Music is playing. Allow Media & Apple Music in Settings."
                : "Start a song in Apple Music and its lyrics appear here."
        }
        switch model.spotifyState {
        case .idle: return "Connect once. After that, just play a song in Spotify."
        case .connecting: return "Connecting to Spotify…"
        case .authorizing: return "Waiting for Spotify to confirm…"
        case .connected: return "Connected. Play a song in Spotify and its lyrics appear here."
        case .failed(let reason): return reason
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: isSpotify ? "waveform.circle.fill" : "music.note.house.fill")
                .font(.system(size: 46))
                .foregroundStyle(.white.opacity(0.88))
            Text("Ready when the music is")
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
            mainButton
                .controlSize(.large)
                .padding(.horizontal, 24)
                .padding(.top, 4)
            Button("Try Demo Song") { model.toggleDemo() }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.82))
                .frame(minHeight: 44)
            Spacer()
            HowItWorksButton()
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.72))
                .frame(minHeight: 44)
        }
    }

    @ViewBuilder private var mainButton: some View {
        if isSpotify, model.spotifyState != .connected {
            Button { model.connectSpotify() } label: {
                HStack(spacing: 8) {
                    if isBusy { ProgressView().tint(.black) }
                    Text(isBusy ? "Connecting…" : "Connect Spotify")
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(red: 0.11, green: 0.73, blue: 0.33))
            .foregroundStyle(.black)
            .disabled(model.spotifyState == .connecting)
        } else if !isSpotify, model.appleMusicDenied {
            openButton("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
        } else {
            openButton("Open \(model.activeSource.rawValue)") { model.openProviderApp() }
        }
    }

    private func openButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.headline).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(.white)
        .foregroundStyle(.black)
    }
}

private struct SpinningVinylArtwork: View {
    let image: UIImage?
    let accent: Color
    let isPlaying: Bool

    var body: some View {
        TimelineView(.animation(paused: !isPlaying)) { timeline in
            let degrees = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 6.0) * 60.0
            ZStack {
                Circle()
                    .fill(Color(red: 0.08, green: 0.08, blue: 0.09))
                    .overlay(Circle().strokeBorder(.white.opacity(0.16), lineWidth: 1))
                Circle()
                    .strokeBorder(.white.opacity(0.10), lineWidth: 1)
                    .padding(4)

                Group {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Circle().fill(accent.opacity(0.7))
                    }
                }
                .frame(width: 34, height: 34)
                .clipShape(Circle())

                Circle()
                    .fill(.black.opacity(0.85))
                    .frame(width: 8, height: 8)
                    .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.8))
            }
            .rotationEffect(.degrees(degrees))
        }
    }
}
