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
                .task { model.start() }
                .onOpenURL { url in model.handleOpenURL(url) }
                .onChange(of: scenePhase) { _, newPhase in
                    model.handleScenePhase(newPhase)
                }
        }
    }
}

struct IOSContentView: View {
    let model: IOSPlayerModel

    private var backdrop: Color {
        let c = model.accent
        return Color(red: c.r * 0.22 + 0.05, green: c.g * 0.22 + 0.05, blue: c.b * 0.22 + 0.06)
    }

    private var selectedProviderBinding: Binding<IOSPlayerModel.ActiveSource> {
        Binding(
            get: { model.activeSource == .spotify ? .spotify : .appleMusic },
            set: { model.selectProvider($0) }
        )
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
                sourceSwitcherBar
                if model.hasTrack {
                    nowPlayingHeader
                }
                lyricsArea
                if model.hasTrack {
                    transportBar
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
        .preferredColorScheme(.dark)
    }

    // Native segmented switcher between Apple Music and Spotify + compact Demo toggle.
    private var sourceSwitcherBar: some View {
        HStack(spacing: 10) {
            Picker("Music Source", selection: selectedProviderBinding) {
                Text("Spotify").tag(IOSPlayerModel.ActiveSource.spotify)
                Text("Apple Music").tag(IOSPlayerModel.ActiveSource.appleMusic)
            }
            .pickerStyle(.segmented)

            Button(model.isDemoMode ? "Live" : "Demo") {
                model.toggleDemo()
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.white.opacity(model.isDemoMode ? 0.28 : 0.14), in: Capsule())
            .foregroundStyle(.white)
        }
    }

    private var nowPlayingHeader: some View {
        HStack(spacing: 12) {
            SpinningVinylArtwork(image: model.artwork, accent: model.accent.color, isPlaying: model.isPlaying)
                .frame(width: 54, height: 54)

            VStack(alignment: .leading, spacing: 2) {
                Text(model.title)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if model.activeSource == .spotify {
                        Circle()
                            .fill(model.isSpotifyConnected ? Color.green : Color.orange)
                            .frame(width: 6, height: 6)
                    }
                    Text("\(model.artist) — \(model.activeSource.rawValue)")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            if !model.isDemoMode {
                Button {
                    model.openProviderApp()
                } label: {
                    Image(systemName: "arrow.up.forward.app.fill")
                        .font(.title3)
                        .foregroundStyle(.white.opacity(0.82))
                        .frame(width: 36, height: 36)
                        .background(.white.opacity(0.14), in: Circle())
                }
                .accessibilityLabel("Open \(model.activeSource.rawValue)")
            }
        }
        .padding(.vertical, 4)
    }

    private var lyricsArea: some View {
        Group {
            if !model.hasTrack {
                emptyNativeView
            } else if model.isLoadingLyrics {
                VStack(spacing: 10) {
                    Spacer()
                    ProgressView().tint(.white)
                    Text("Finding synced lyrics…")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.72))
                    Spacer()
                }
            } else if model.lines.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Text(model.title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    Text("No synced lyrics found for this track.")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.68))
                    Spacer()
                }
            } else {
                let active = model.activeLineIndex()
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 20) {
                            ForEach(Array(model.lines.enumerated()), id: \.offset) { idx, line in
                                let isCurrent = idx == active
                                Text(line.text)
                                    .font(.system(size: isCurrent ? 30 : 22, weight: .bold))
                                    .foregroundStyle(.white.opacity(isCurrent ? 1.0 : 0.36))
                                    .scaleEffect(isCurrent ? 1.0 : 0.96, anchor: .leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id(idx)
                                    .onTapGesture { model.seek(to: line.time) }
                            }
                        }
                        .padding(.vertical, 48)
                    }
                    .mask {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .black, location: 0.08),
                                .init(color: .black, location: 0.90),
                                .init(color: .clear, location: 1.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    .onChange(of: active) { _, newIndex in
                        guard let newIndex else { return }
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo(newIndex, anchor: .center)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Clean, native empty screen when nothing is playing, with direct provider launch & sync actions.
    private var emptyNativeView: some View {
        let isSpotify = model.activeSource == .spotify
        return VStack(spacing: 16) {
            Spacer()

            Image(systemName: isSpotify ? "waveform.circle.fill" : "music.note.house.fill")
                .font(.system(size: 46))
                .foregroundStyle(.white.opacity(0.88))

            Text("Ready when the music is")
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)

            Text(
                isSpotify
                    ? "Connect or open Spotify to sync the current song to your Home Screen widgets."
                    : "Start a song in Apple Music to sync live lyrics to your Home Screen widgets."
            )
            .font(.subheadline)
            .foregroundStyle(.white.opacity(0.75))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 14)

            if let status = model.spotifyStatusMessage, isSpotify {
                Text(status)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
            }

            VStack(spacing: 10) {
                if isSpotify {
                    Button {
                        model.connectSpotify()
                    } label: {
                        Label(
                            model.isSpotifyConnected ? "Sync with Spotify" : "Connect & Open Spotify",
                            systemImage: "arrow.triangle.2.circlepath"
                        )
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(red: 0.11, green: 0.73, blue: 0.33))
                    .foregroundStyle(.black)
                } else {
                    Button {
                        model.openProviderApp()
                    } label: {
                        Label("Open Apple Music", systemImage: "music.note")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.white)
                    .foregroundStyle(.black)
                }

                Button("Try Demo Song") {
                    model.toggleDemo()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.82))
                .padding(.top, 2)
            }
            .padding(.horizontal, 24)
            .padding(.top, 4)

            Spacer()
        }
    }

    private var transportBar: some View {
        VStack(spacing: 8) {
            if model.duration > 0 {
                VStack(spacing: 4) {
                    Slider(
                        value: Binding(
                            get: { model.position },
                            set: { model.seek(to: $0) }
                        ),
                        in: 0...max(model.duration, 1)
                    )
                    .tint(.white)

                    HStack {
                        Text(formatTime(model.position))
                        Spacer()
                        Text("-\(formatTime(max(0, model.duration - model.position)))")
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.6))
                }
            }

            HStack(spacing: 42) {
                Button { model.previousTrack() } label: {
                    Image(systemName: "backward.fill").font(.title2)
                }
                Button { model.playPause() } label: {
                    Image(systemName: model.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 50))
                }
                Button { model.nextTrack() } label: {
                    Image(systemName: "forward.fill").font(.title2)
                }
            }
            .foregroundStyle(.white)
            .padding(.bottom, 4)
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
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
