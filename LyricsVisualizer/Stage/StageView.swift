import SwiftUI

/// The full screen: the song set like its own record sleeve. One flat colour from the
/// cover, one ink, very large type, and a credits line along the bottom that turns into
/// the player when the pointer moves.
struct StageView: View {
    let app: AppState
    /// In the Mini Player: a small window you can drag from anywhere.
    var isMini = false

    @AppStorage(Pref.keepControlsVisible) private var keepControlsVisible = false
    @AppStorage(Pref.backdrop) private var backdrop = Backdrop.album
    @AppStorage(Pref.miniStyle) private var miniStyle = MiniStyle.vinyl

    @State private var controlsShownAt: ContinuousClock.Instant? = .now

    var body: some View {
        if isMini && miniStyle == .vinyl {
            MiniVinylView(app: app)
        } else {
            stageBody
        }
    }

    @ViewBuilder
    private var stageBody: some View {
        let palette = app.stagePalette(backdrop)
        GeometryReader { proxy in
            let margin = StageCanvas.margin(for: proxy.size)
            StageCanvas(app: app, bottomInset: StageCredits.height)
                .contentShape(.rect)
                .gesture(WindowDragGesture(), isEnabled: isMini)
                .overlay(alignment: .bottom) {
                    StageCredits(model: app.model, palette: palette,
                                 showsControls: controlsShownAt != nil || (keepControlsVisible && !isMini),
                                 isNarrow: proxy.size.width < 760, isMini: isMini) {
                        if isMini { app.show(.stage) } else { app.setLyrics(false) }
                    }
                    .padding([.horizontal, .bottom], margin)
                }
                .overlay(alignment: .topTrailing) {  // the bottom row is full at the smallest size
                    if isMini, controlsShownAt != nil {
                        Button("Show Now Playing Window", systemImage: "macwindow") { app.showNowPlaying() }
                            .labelStyle(.iconOnly)
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 30, height: 30)
                            .background(.regularMaterial, in: .circle)
                            .contentShape(.circle)
                            .buttonStyle(PressableStyle())
                            .help("Show Now Playing Window")
                            .padding(8)
                            .foregroundStyle(palette.ink.color)
                            .environment(\.colorScheme, palette.isDark ? .dark : .light)
                            .transition(.opacity)
                    }
                }
        }
        .ignoresSafeArea()
        .onContinuousHover { phase in
            showControls()
            guard isMini else { return }
            if case .ended = phase { app.showMiniButtons(false) } else { app.showMiniButtons(true) }
        }
        .onKeyPress { _ in showControls(); return .ignored }
        .onExitCommand { if !isMini { app.setLyrics(false) } }  // Esc
        .lyricsFileSupport(model: app.model, lyrics: app.lyrics, presentsPanels: false)
        .task(id: controlsShownAt) {  // hide 2.5 s after the last pointer move or key
            guard controlsShownAt != nil else { return }
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.15)) { controlsShownAt = nil }
            if isMini { app.showMiniButtons(false) }
            if !isMini { NSCursor.setHiddenUntilMouseMoves(true) }  // like a video player
        }
    }

    private func showControls() {
        if controlsShownAt == nil { withAnimation(.easeOut(duration: 0.2)) { controlsShownAt = .now } }
        else { controlsShownAt = .now }
    }
}

/// The sleeve itself, without the credits: everything scales with the size it's given, so
/// the Full Screen page shows this same view as its preview.
struct StageCanvas: View {
    let app: AppState
    /// Kept free at the bottom for the credits line, in points.
    var bottomInset: CGFloat = 0
    /// Changing it plays the moves again (the Full Screen page's preview).
    var replay = 0

    @AppStorage(Pref.stageLayout) private var layout = StageLayout.poster
    @AppStorage(Pref.stageAlignment) private var alignment = StageAlignment.leading
    @AppStorage(Pref.typeface) private var typeface = Typeface.standard
    @AppStorage(Pref.stageMoves) private var moves = StageMoves.standard
    @AppStorage(Pref.movesMixed) private var movesMixed = true
    @AppStorage(Pref.pictureDarken) private var pictureDarken = 0.55
    @AppStorage(Pref.moveStrength) private var moveStrength = MoveStrength.medium
    @AppStorage(Pref.backdrop) private var backdrop = Backdrop.album
    @AppStorage(Pref.stageVisual) private var chosenVisual = StageVisual.silk
    @AppStorage(Pref.visualShuffle) private var shuffle = false
    @AppStorage(Pref.shuffledVisuals) private var shuffledVisuals = StageVisual.text(from: Set(StageVisual.allCases))
    @AppStorage(TextScale.key) private var textScale = TextScale.default
    @AppStorage(Pref.stardustPictures) private var stardustPictures = true
    @AppStorage(Pref.stardustLine) private var stardustLine = true

    @State private var lineIndex: Int?
    /// After 60 s paused the stage shows the title instead of a half-sung line.
    @State private var longPause = false

    private var model: PlayerModel { app.model }
    private var lyrics: LyricsStore { app.lyrics }

    /// The same on all four sides, for the type and the credits alike.
    /// The light on screen: the chosen one, or the shuffle's pick for this song.
    private var visual: StageVisual {
        shuffle ? app.shuffledVisual(from: StageVisual.set(from: shuffledVisuals)) : chosenVisual
    }

    /// Every word's start, in order, for the visual's pulse.
    private var wordStarts: [Double] {
        lyrics.words?.lines.flatMap { $0.words.map(\.start) } ?? []
    }

    static func margin(for size: CGSize) -> CGFloat { min(size.width * 0.05, size.height * 0.08) }

    var body: some View {
        let palette = app.stagePalette(backdrop)
        GeometryReader { proxy in
            let margin = Self.margin(for: proxy.size)
            let inset = bottomInset == 0 ? margin : margin + bottomInset + margin * 0.75
            let box = CGSize(width: max(proxy.size.width - margin * 2, 1),
                             height: max(proxy.size.height - margin - inset, 1))
            content(box: box, full: proxy.size, palette: palette)
                // What doesn't fill the box sits in the middle: opposite margins always match.
                .frame(width: box.width, height: box.height)
                .padding(.top, margin)
                .padding(.horizontal, margin)
        }
        .background {
            if backdrop == .picture, let media = app.background {
                BackgroundMediaView(media: media, darken: pictureDarken, tint: app.colors.tint, isPlaying: model.clock.isRunning)
                    .background(palette.field.color)
            } else if palette.isVisual {
                let colors = app.visualColors
                StageVisualView(visual: visual, first: colors.0, second: colors.1, isRunning: model.clock.isRunning,
                                wordStarts: wordStarts, clock: model.clock, offset: lyrics.totalOffset, pulse: app.pulse)
                    .background(palette.field.color)
                    .onAppear { app.pulse.viewers += 1 }
                    .onDisappear { app.pulse.viewers -= 1 }
            } else {
                palette.field.color
                    .animation(.easeInOut(duration: 0.6), value: palette.field)  // a new album fades in
            }
        }
        .foregroundStyle(palette.ink.color)
        .environment(\.colorScheme, palette.isDark ? .dark : .light)
        .task(id: model.clock.isRunning) {
            longPause = false
            guard !model.clock.isRunning else { return }
            try? await Task.sleep(for: .seconds(60))
            if !Task.isCancelled { longPause = true }
        }
        .followCues(lyrics.words?.lines.map(\.start) ?? [], clock: model.clock,
                    offset: lyrics.totalOffset + WordTiming.leadIn, current: $lineIndex)
    }

    @ViewBuilder
    private func content(box: CGSize, full: CGSize, palette: StagePalette) -> some View {
        if let track = model.track {
            if !longPause, case .synced(let synced) = lyrics.state {
                if let words = lyrics.words { lines(synced, words, track: track, box: box, full: full, palette: palette) }
            } else if !longPause, case .plain(let text) = lyrics.state {
                ScrollView {
                    Text(text)
                        .font(typeface.font(size: full.height * 0.04))
                        .lineSpacing(full.height * 0.012)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, full.height * 0.1)
                }
                .scrollIndicators(.never)
            } else {
                // One stable titleCard across loading → notFound / instrumental / failed so the
                // title never jumps or restarts its entrance animation when the note appears.
                let note: String? = switch lyrics.state {
                case _ where longPause: nil
                case .loading, .idle: nil
                case .instrumental: "Instrumental"
                case .notFound: "No lyrics found for this song"
                case .unsupported(let reason), .failed(let reason): reason
                case .synced, .plain: nil
                }
                title(track, note: note, box: box, palette: palette)
            }
        } else {
            titleCard("Play a song", note: "Lyrics appear here as soon as Spotify or Apple Music starts.",
                      box: box, palette: palette)
        }
    }

    @ViewBuilder
    private func lines(_ synced: SyncedLyrics, _ words: WordLyrics, track: TrackInfo,
                       box: CGSize, full: CGSize, palette: StagePalette) -> some View {
        let offset = lyrics.totalOffset
        if layout == .lines {
            LyricsView(lyrics: synced, words: words, clock: model.clock, offset: offset,
                       style: .init(fontSize: full.height * 0.075 * textScale, typeface: typeface,
                                    palette: palette, alignment: alignment)) { seconds in
                Task { await model.send(.seek(seconds)) }
            }
            .id(synced)
            // Runs off the top of the screen, and fades out before the credits.
            .mask {
                LinearGradient(stops: [.init(color: .black, location: 0.88), .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .padding(.top, -Self.margin(for: full))
        } else if layout == .stardust {
            // Breaks and the end are drawn by the layout itself: the strokes become a record.
            let index = lineIndex ?? lineNow(in: words)
            StardustLayout(line: index.flatMap { words.lines.indices.contains($0) ? words.lines[$0] : nil },
                           // The next line with words: blank lines between verses aren't breaks.
                           next: words.lines.first { $0.start > (index.map { words.lines[$0].start } ?? -.infinity)
                                                     && !$0.words.isEmpty },
                           clock: model.clock, offset: offset, typeface: typeface, palette: palette,
                           accent: stardustAccent(palette), box: box,
                           showsLine: stardustLine, showsPictures: stardustPictures)
                .id(synced)
        } else if let gap = gap(in: words) {
            // Nothing is being sung: the song's name, and dots counting down to the voice.
            title(track, box: CGSize(width: box.width, height: box.height * 0.86), palette: palette)
                .frame(width: box.width, height: box.height * 0.86)
                .frame(width: box.width, height: box.height, alignment: .top)
                .overlay(alignment: .bottom) {
                    GapDots(start: gap.lowerBound, end: gap.upperBound, clock: model.clock, offset: offset,
                            isCurrent: true, size: full.height * 0.018)
                }
        } else {
            let index = lineIndex ?? lineNow(in: words) ?? 0
            if words.lines.indices.contains(index), !words.lines[index].words.isEmpty {
                let line = words.lines[index]
                Group {
                    if layout == .word {
                        WordLayout(line: line, clock: model.clock, offset: offset, typeface: typeface,
                                   palette: palette, motion: motion(index), box: box)
                    } else {
                        PosterText(words: line.words, clock: model.clock, offset: offset, typeface: typeface,
                                   palette: palette, motion: motion(index), box: box)
                    }
                }
                .id([index, replay])  // the old line is cut, never faded behind the new one
            } else if index == words.lines.count - 1 {  // sung out: end on the title
                title(track, box: box, palette: palette)
            }
        }
    }

    /// For the first frame, before `followCues` has set `lineIndex`: opening the stage in the
    /// middle of a song shows the right words straight away.
    private func lineNow(in words: WordLyrics) -> Int? {
        let now = model.clock.position() + lyrics.totalOffset + WordTiming.leadIn
        return words.lines.lastIndex { $0.start <= now }
    }

    /// The instrumental break playing now, if it's a long one; the intro counts too.
    private func gap(in words: WordLyrics) -> ClosedRange<Double>? {
        guard let index = lineIndex ?? lineNow(in: words) else {
            guard let first = words.lines.first, first.start > LyricsView.minimumGap else { return nil }
            return 0...first.start
        }
        guard words.lines.indices.contains(index) else { return nil }
        let line = words.lines[index]
        guard line.words.isEmpty, line.end - line.start > LyricsView.minimumGap else { return nil }
        return line.start...line.end
    }

    /// Stardust's flecks and record label: the album colour, light enough on a dark field.
    private func stardustAccent(_ palette: StagePalette) -> Color {
        guard palette.isDark else { return palette.ink.color }
        return (model.coverColor ?? AlbumColor.demo).saturated(by: 1.4).withLuminance(0.42).color
    }

    private func motion(_ turn: Int) -> StageMotion {
        StageMotion(moves: moves, isMixed: movesMixed, strength: moveStrength, turn: turn)
    }

    private func title(_ track: TrackInfo, note: String? = nil, box: CGSize, palette: StagePalette) -> some View {
        titleCard(track.shortTitle, note: note, box: box, palette: palette)
    }

    private func titleCard(_ text: String, note: String?, box: CGSize, palette: StagePalette) -> some View {
        let noteSize = box.height * 0.04
        return VStack(alignment: .leading, spacing: box.height * 0.05) {
            PosterText(words: TimedWord.still(text), clock: model.clock, offset: 0, typeface: typeface,
                       palette: palette, motion: motion(0),
                       box: CGSize(width: box.width, height: box.height * 0.82))
            Text(note ?? " ")
                .font(Typeface.helvetica.font(size: noteSize))
                .lineLimit(2)
                .opacity(note == nil ? 0 : 1)
                .animation(.easeOut(duration: 0.2), value: note)
        }
        .id("\(text) \(replay)")
    }
}

/// One word at a time, as big as it fits, over the whole line in small type. Very short
/// words share a beat.
private struct WordLayout: View {
    let line: WordLine
    let clock: PlaybackClock
    let offset: Double
    let typeface: Typeface
    let palette: StagePalette
    let motion: StageMotion
    let box: CGSize

    @State private var beat: Int?

    var body: some View {
        let beats = WordTiming.beats(of: line)
        let current = min(beat ?? 0, beats.count - 1)
        // Every word in the middle: the eye stays in one place.
        VStack(spacing: box.height * 0.07) {
            PosterText(words: [beats[current]], clock: clock, offset: offset, typeface: typeface, palette: palette,
                       motion: wordMotion(current),
                       box: CGSize(width: box.width, height: box.height * 0.8))
                .id(current)
                .frame(height: box.height * 0.8)
            KaraokeText(words: line.words, clock: clock, offset: offset, ink: palette.ink.color,
                        lit: palette.lit.color, upcomingOpacity: palette.upcoming)
                .font(typeface.font(size: box.height * 0.055))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .frame(width: box.width)
        .followCues(beats.map(\.start), clock: clock, offset: offset + WordTiming.leadIn, current: $beat)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.words.map(\.text).joined(separator: " "))
    }

    private func wordMotion(_ word: Int) -> StageMotion {
        var motion = motion
        motion.isWord = true
        if motion.isMixed { motion.turn += word }
        return motion
    }
}

/// Along the bottom edge: cover, title and artist. The player controls join them on the
/// same line while the pointer moves.
private struct StageCredits: View {
    let model: PlayerModel
    let palette: StagePalette
    let showsControls: Bool
    /// No room for the title and the controls together: they take turns.
    let isNarrow: Bool
    let isMini: Bool
    /// Leaves full screen, or enters it from the Mini Player.
    let toggleFullScreen: () -> Void

    static let height: CGFloat = 48

    var body: some View {
        HStack(spacing: isNarrow ? 16 : 32) {
            if let track = model.track {
                HStack(spacing: 14) {
                    ArtworkView(image: model.artwork, color: palette.ink.color.opacity(0.25), size: 48, radius: 3)
                    if !(isNarrow && showsControls) { VStack(alignment: .leading, spacing: 2) {
                        Text(track.title).font(Typeface.helvetica.font(size: 17))
                        Text(track.artist).font(.custom("HelveticaNeue", size: 15))
                    }
                    .lineLimit(1) }
                }
                .accessibilityElement(children: .combine)
                .layoutPriority(1)
            } else {
                Button("Play Demo") { Task { await model.setDemo(true) } }.controlSize(.large)
            }
            Spacer(minLength: 0)
            if showsControls {
                HStack(spacing: isNarrow ? 12 : 24) {
                    if let track = model.track {
                        SeekBar(model: model, duration: track.duration, isInline: true)
                            .frame(minWidth: 90, maxWidth: 420)
                        PlayerControls(model: model)
                        if !isNarrow {
                            VolumeSlider(model: model, isCompact: true)
                                .frame(width: 110)
                        }
                    }
                    if isMini {
                        Button("Vinyl Card", systemImage: "opticaldisc") {
                            UserDefaults.standard.set(MiniStyle.vinyl.rawValue, forKey: Pref.miniStyle)
                        }
                        .labelStyle(.iconOnly)
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 34, height: 34)
                        .contentShape(.circle)
                        .buttonStyle(PressableStyle())
                        .help("Switch Mini Player to Vinyl Card")
                    }
                    Button(isMini ? "Full Screen" : "Exit Full Screen",
                           systemImage: isMini ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left",
                           action: toggleFullScreen)
                        .labelStyle(.iconOnly)
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 34, height: 34)
                        .contentShape(.circle)
                        .buttonStyle(PressableStyle())
                        .help(isMini ? "Full Screen" : "Exit Full Screen")
                        .padding(.trailing, -9)  // the symbol, not its button, ends on the margin
                }
                .transition(.opacity)
            }
        }
        .frame(height: Self.height)
        .foregroundStyle(palette.ink.color)
        .tint(palette.ink.color)
        .environment(\.colorScheme, palette.isDark ? .dark : .light)
    }
}

extension TrackInfo {
    /// The title without "(feat. …)", "- Remastered 2011" and the like, for setting it big.
    nonisolated var shortTitle: String {
        var short = Substring(title)
        for mark in [" (", " [", " - ", " – "] {
            if let cut = short.range(of: mark), cut.lowerBound != short.startIndex { short = short[..<cut.lowerBound] }
        }
        return short.trimmingCharacters(in: .whitespaces).isEmpty ? title : String(short)
    }
}
