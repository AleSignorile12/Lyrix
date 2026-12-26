import SwiftUI

/// Dynamic-Lyrics-inspired floating Vinyl Card for the macOS Mini Player (`⇧⌘M`):
/// silky 60 fps spinning vinyl record with real album art, live word-by-word lyrics,
/// and inline playback controls on your flat record-sleeve palette.
struct MiniVinylView: View {
    let app: AppState

    @AppStorage(Pref.miniStyle) private var miniStyle = MiniStyle.vinyl
    @AppStorage(Pref.backdrop) private var backdrop = Backdrop.album
    @AppStorage(Pref.typeface) private var typeface = Typeface.standard

    @State private var lineIndex: Int?
    @State private var isHovering = false

    private var model: PlayerModel { app.model }
    private var lyrics: LyricsStore { app.lyrics }

    private var activeLines: [WordLine] {
        lyrics.words?.lines ?? []
    }

    var body: some View {
        let palette = app.stagePalette(backdrop)
        let surface = sleeveSurface(from: palette)

        GeometryReader { proxy in
            let compact = proxy.size.height < 210
            let isNarrow = proxy.size.width < 480
            let discSize = min(max(proxy.size.height - (compact ? 36 : 48), 96), min(proxy.size.width * 0.36, 220))

            ZStack {
                surface.ignoresSafeArea()

                HStack(spacing: compact ? 16 : 22) {
                    leftColumn(palette: palette, compact: compact, isNarrow: isNarrow)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

                    SpinningVinylDisc(
                        artwork: model.artwork,
                        accent: (model.coverColor ?? AlbumColor.fallback(for: model.track?.id ?? "LV")).color,
                        holeColor: surface,
                        isPlaying: model.clock.isRunning,
                        size: discSize
                    )
                }
                .padding(.horizontal, compact ? 18 : 24)
                .padding(.vertical, compact ? 14 : 20)
            }
            .contentShape(.rect)
            .gesture(WindowDragGesture())
        }
        .ignoresSafeArea()
        .foregroundStyle(Color.white)
        .tint(Color.white)
        .environment(\.colorScheme, .dark)
        .onContinuousHover { phase in
            let inside: Bool
            if case .ended = phase { inside = false } else { inside = true }
            if isHovering != inside {
                withAnimation(.easeOut(duration: 0.15)) { isHovering = inside }
                app.showMiniButtons(inside)
            }
        }
        .lyricsFileSupport(model: model, lyrics: lyrics, presentsPanels: false)
        .task(id: "\(lyrics.lyricsID)-\(model.clock.anchor)-\(lyrics.totalOffset)") {
            await trackActiveLine()
        }
    }

    @ViewBuilder
    private func leftColumn(palette: StagePalette, compact: Bool, isNarrow: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 6) {
            // Top eyebrow: track title + artist
            HStack(spacing: 6) {
                if let track = model.track {
                    Text(track.shortTitle.uppercased())
                        .font(.system(size: 11, weight: .bold))
                        .tracking(0.5)
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                    if !track.artist.isEmpty {
                        Text("– \(track.artist)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.52))
                            .lineLimit(1)
                    }
                } else {
                    Text("LYRIX")
                        .font(.system(size: 11, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(.white.opacity(0.75))
                }
                Spacer(minLength: 0)
                if isNarrow { nowPlayingButton }  // the bottom row is full
            }
            .padding(.top, isHovering ? 12 : 0)

            Spacer(minLength: 2)

            // Synced lyrics block (live word-by-word KaraokeText)
            lyricsBlock(compact: compact)

            Spacer(minLength: 2)

            // Bottom transport + SeekBar + style switcher + Full Screen
            HStack(spacing: 12) {
                if let track = model.track {
                    PlayerControls(model: model)
                    SeekBar(model: model, duration: track.duration, isInline: true)
                        .frame(minWidth: 60)
                } else {
                    Button("Play Demo") { Task { await model.setDemo(true) } }
                        .controlSize(.small)
                    Spacer(minLength: 0)
                }

                if !isNarrow { nowPlayingButton }

                Button("Switch to Stage view", systemImage: "rectangle.on.rectangle") {
                    miniStyle = .stage
                }
                .labelStyle(.iconOnly)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.75))
                .buttonStyle(.plain)
                .help("Switch Mini Player to Stage view")

                Button("Full Screen", systemImage: "arrow.up.left.and.arrow.down.right") {
                    app.show(.stage)
                }
                .labelStyle(.iconOnly)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.75))
                .buttonStyle(.plain)
                .help("Full Screen")
            }
        }
    }

    private var nowPlayingButton: some View {
        Button("Show Now Playing Window", systemImage: "macwindow") { app.showNowPlaying() }
            .labelStyle(.iconOnly)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white.opacity(0.75))
            .buttonStyle(.plain)
            .help("Show Now Playing Window")
    }

    private func lineText(_ line: WordLine) -> String {
        line.words.map(\.text).joined(separator: " ")
    }

    @ViewBuilder
    private func lyricsBlock(compact: Bool) -> some View {
        let lines = activeLines
        if model.track == nil {
            Text("Play a song in Spotify or Apple Music")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(2)
        } else if lines.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text(model.track?.shortTitle ?? "")
                    .font(typeface.font(size: compact ? 20 : 24))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                if case .loading = lyrics.state {
                    Text("Finding synced lyrics…")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
        } else if let idx = lineIndex, idx < lines.count {
            VStack(alignment: .leading, spacing: compact ? 3 : 5) {
                if !compact, idx > 0 {
                    Text(lineText(lines[idx - 1]))
                        .font(typeface.font(size: 13))
                        .foregroundStyle(.white.opacity(0.36))
                        .lineLimit(1)
                }

                KaraokeText(
                    words: lines[idx].words,
                    clock: model.clock,
                    offset: lyrics.totalOffset,
                    ink: .white,
                    upcomingOpacity: 0.42
                )
                .font(typeface.font(size: compact ? 21 : 25))
                .lineLimit(3)
                .minimumScaleFactor(0.65)
                .fixedSize(horizontal: false, vertical: true)
                .id("\(lyrics.lyricsID)-\(idx)")

                if idx + 1 < lines.count {
                    Text(lineText(lines[idx + 1]))
                        .font(typeface.font(size: 13))
                        .foregroundStyle(.white.opacity(0.54))
                        .lineLimit(1)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 3) {
                Text(model.track?.shortTitle ?? "")
                    .font(typeface.font(size: compact ? 20 : 24))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                if let first = lines.first {
                    Text(lineText(first))
                        .font(typeface.font(size: 13))
                        .foregroundStyle(.white.opacity(0.54))
                        .lineLimit(1)
                }
            }
        }
    }

    private func sleeveSurface(from palette: StagePalette) -> Color {
        if backdrop == .black {
            return Color(red: 0.08, green: 0.08, blue: 0.09)
        }
        let rgb = model.coverColor ?? AlbumColor.fallback(for: model.track?.id ?? "LV")
        return Color(
            red: rgb.r * 0.28 + 0.06,
            green: rgb.g * 0.28 + 0.06,
            blue: rgb.b * 0.28 + 0.07
        )
    }

    /// Follows the active line at exact timestamps (same precision as StageCanvas / Overlay).
    private func trackActiveLine() async {
        let lines = activeLines
        guard !lines.isEmpty else { lineIndex = nil; return }

        while !Task.isCancelled {
            let now = model.clock.position() + lyrics.totalOffset + WordTiming.leadIn
            let idx = lines.lastIndex(where: { $0.start <= now })
            if lineIndex != idx {
                lineIndex = idx
            }

            guard model.clock.isRunning else { return }
            let nextIndex = (idx ?? -1) + 1
            guard nextIndex < lines.count else { return }
            let wait = max(0.02, lines[nextIndex].start - now)
            try? await Task.sleep(for: .seconds(wait))
        }
    }
}

/// Silky 60 fps spinning vinyl record for macOS Mini Player.
/// Keeps its exact angle when paused and resumes smoothly from where it stopped.
private struct SpinningVinylDisc: View {
    let artwork: NSImage?
    let accent: Color
    let holeColor: Color
    let isPlaying: Bool
    let size: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var accumulatedDegrees: Double = 0
    @State private var spinStartedAt: Date = .now

    /// 33⅓ RPM feels lively yet relaxed (~10°/s -> 1 revolution every 10s looks cleanest on screen).
    private static let degreesPerSecond: Double = 36.0

    var body: some View {
        TimelineView(.animation(paused: !isPlaying || reduceMotion)) { timeline in
            let currentDegrees: Double = {
                guard isPlaying, !reduceMotion else { return accumulatedDegrees }
                let elapsed = max(0, timeline.date.timeIntervalSince(spinStartedAt))
                return accumulatedDegrees + elapsed * Self.degreesPerSecond
            }()

            ZStack {
                // Rotating record + grooves + center album-art label
                ZStack {
                    Circle()
                        .fill(Color(red: 0.07, green: 0.07, blue: 0.08))
                        .overlay(Circle().strokeBorder(.white.opacity(0.14), lineWidth: 1))

                    ForEach([0.07, 0.13, 0.19, 0.24], id: \.self) { frac in
                        Circle()
                            .strokeBorder(.white.opacity(0.07), lineWidth: 1)
                            .padding(size * frac)
                    }

                    let labelSize = size * 0.58
                    Group {
                        if let artwork {
                            Image(nsImage: artwork)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Circle()
                                .fill(accent.opacity(0.8))
                        }
                    }
                    .frame(width: labelSize, height: labelSize)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(.black.opacity(0.35), lineWidth: 1))
                }
                .rotationEffect(.degrees(currentDegrees))

                // Fixed light sheen over the vinyl grooves (stays still while record turns underneath)
                Circle()
                    .strokeBorder(
                        AngularGradient(
                            colors: [.clear, .white.opacity(0.16), .clear, .clear, .white.opacity(0.10), .clear],
                            center: .center
                        ),
                        lineWidth: size * 0.18
                    )
                    .padding(size * 0.02)
                    .allowsHitTesting(false)

                // Center spindle hole
                Circle()
                    .fill(holeColor)
                    .frame(width: size * 0.12, height: size * 0.12)
                    .overlay(Circle().strokeBorder(.white.opacity(0.28), lineWidth: 1))
            }
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
        }
        .onChange(of: isPlaying) { wasPlaying, nowPlaying in
            let now = Date()
            if wasPlaying && !nowPlaying {
                accumulatedDegrees = (accumulatedDegrees + max(0, now.timeIntervalSince(spinStartedAt)) * Self.degreesPerSecond)
                    .truncatingRemainder(dividingBy: 360)
            } else if !wasPlaying && nowPlaying {
                spinStartedAt = now
            }
        }
        .onAppear {
            spinStartedAt = .now
        }
    }
}
