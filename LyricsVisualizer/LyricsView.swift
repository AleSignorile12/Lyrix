import SwiftUI

/// The lyrics as a scrolling list, the current line filling word by word and kept in the
/// middle. Used by the full screen's Lines layout and the Now Playing page.
struct LyricsView: View {
    let lyrics: SyncedLyrics
    let words: WordLyrics
    let clock: PlaybackClock
    /// Seconds added to the clock: positive shows lyrics earlier (Core #7).
    let offset: Double
    let style: Style
    let onSeek: (Double) -> Void

    struct Style {
        var fontSize: CGFloat
        var typeface: Typeface
        var palette: StagePalette
        var alignment: StageAlignment = .leading
        var margin: CGFloat = 0
    }

    /// Lines scale with the text; 1 = the old 28 pt window size.
    private var textScale: Double { style.fontSize / 28 }
    /// The lines around the current one: still readable (3:1 or more, large text).
    private var dimmed: Double { max(style.palette.upcoming, contrast == .increased ? 0.75 : 0) }
    private var horizontal: HorizontalAlignment { style.alignment == .center ? .center : .leading }
    private var frameAlignment: Alignment { style.alignment == .center ? .center : .leading }

    /// Breaks longer than this get the breathing dots (brief §3: "more than 4 s").
    static let minimumGap = 4.0

    /// After the user scrolls, auto-scroll waits this long before following again (C6).
    static let resumeDelay = Duration.seconds(5)

    @State private var current: Int?
    /// The scroll view's visible height; sets the space above the first line.
    @State private var viewportHeight: CGFloat = 400
    /// True while the user is reading elsewhere; auto-scroll pauses (risk C6).
    @State private var isBrowsing = false
    /// When to start following again; set when the user's scroll ends.
    @State private var resumeAt: ContinuousClock.Instant?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    /// Everything that changes *when* lines are due. The timer restarts when it changes.
    private struct Timing: Hashable {
        var anchor: PlaybackClock.Anchor
        var offset: Double
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: horizontal, spacing: 18 * textScale) {  // only visible lines are laid out (E1)
                    if let first = lyrics.lines.first, first.time >= Self.minimumGap {
                        introDots(until: first.time)
                    }
                    ForEach(lyrics.lines.indices, id: \.self) { index in
                        line(index)
                    }
                }
                .frame(maxWidth: 640 * max(1, textScale), alignment: frameAlignment)  // readable line length
                .padding(.horizontal, style.margin)
                // Half the visible height above and below, so even the first and last
                // lines can reach the centre, at any window size or in full screen.
                .padding(.vertical, max(viewportHeight / 2 - 20 * textScale, 40))
                .frame(maxWidth: .infinity, alignment: frameAlignment)
            }
            .scrollIndicators(.never)
            .onScrollPhaseChange { _, phase in
                switch phase {
                case .tracking, .interacting, .decelerating:  // the user is scrolling
                    isBrowsing = true
                    resumeAt = nil
                case .idle where isBrowsing:
                    resumeAt = .now + Self.resumeDelay
                default:
                    break  // .animating = our own scrollTo
                }
            }
            .overlay(alignment: .top) {
                if isBrowsing {
                    Button("Back to Current Line", systemImage: "arrow.down.to.line") {
                        follow(proxy)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.top, 12)
                }
            }
            .onChange(of: current) {
                guard !isBrowsing else { return }
                scroll(proxy, animated: true)
            }
            .onChange(of: style.fontSize) { scroll(proxy, animated: false) }
            // Resizing or full screen changes where the middle is: re-centre (D5).
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                viewportHeight = height
                if !isBrowsing { scroll(proxy, animated: false) }
            }
            .task(id: resumeAt) {
                guard let resumeAt else { return }
                try? await Task.sleep(until: resumeAt)
                if !Task.isCancelled { follow(proxy) }
            }
            .onAppear {
                // Lyrics often appear mid-song. A scrollTo made before the first layout
                // is dropped, so jump to the current line one run-loop turn later.
                Task {
                    current = lyrics.index(at: clock.position() + offset + WordTiming.leadIn)
                    scroll(proxy, animated: false)
                }
            }
        }
        // Restarts only when the clock re-anchors (play, pause, seek, correction)
        // or the offset changes.
        .task(id: Timing(anchor: clock.anchor, offset: offset)) { await followClock() }
    }

    private func line(_ index: Int) -> some View {
        let line = lyrics.lines[index]
        let isCurrent = index == current
        let isBreak = line.text.isEmpty
        let next = lyrics.lines.indices.contains(index + 1) ? lyrics.lines[index + 1].time : nil
        return Button {
            // Core #6: click a line to jump there. Subtract the offset so this line
            // is the one highlighted after the seek.
            onSeek(max(0, line.time - offset))
        } label: {
            Group {
                if isBreak, let next, next - line.time >= Self.minimumGap {
                    GapDots(start: line.time, end: next, clock: clock, offset: offset,
                            isCurrent: isCurrent, size: 10 * textScale)
                } else if isCurrent, !isBreak, words.lines.indices.contains(index) {
                    KaraokeText(words: words.lines[index].words, clock: clock, offset: offset,
                                ink: style.palette.ink.color, lit: style.palette.lit.color,
                                upcomingOpacity: style.palette.upcoming)
                        .font(style.typeface.font(size: style.fontSize))
                        .multilineTextAlignment(style.alignment == .center ? .center : .leading)
                } else {
                    Text(isBreak ? "♪" : line.text)
                        .font(style.typeface.font(size: style.fontSize))
                        .multilineTextAlignment(style.alignment == .center ? .center : .leading)
                }
            }
            .foregroundStyle(style.palette.ink.color)
            .opacity(isCurrent ? 1 : dimmed)
            .frame(maxWidth: .infinity, alignment: frameAlignment)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // VoiceOver (D4): the current line is "selected"; nothing is announced per line,
        // so it stays quiet while the song plays.
        .accessibilityLabel(isBreak ? "Instrumental break" : line.text)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityHint("Plays the song from this line.")
        .id(index)
    }

    /// Before the first line: dots that fill until the singing starts. Id -1 for scrolling.
    private func introDots(until firstLine: Double) -> some View {
        let isCurrent = current == nil
        return GapDots(start: 0, end: firstLine, clock: clock, offset: offset,
                       isCurrent: isCurrent, size: 10 * textScale)
            .foregroundStyle(style.palette.ink.color)
            .opacity(isCurrent ? 1 : dimmed)
            .frame(maxWidth: .infinity, alignment: frameAlignment)
            .accessibilityElement()
            .accessibilityLabel("Intro")
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
            .id(-1)
    }

    private func follow(_ proxy: ScrollViewProxy) {
        isBrowsing = false
        resumeAt = nil
        scroll(proxy, animated: true)
    }

    private func scroll(_ proxy: ScrollViewProxy, animated: Bool) {
        // Before the first line, centre the intro dots if there are any.
        let hasIntro = (lyrics.lines.first?.time ?? 0) >= Self.minimumGap
        guard let current = current ?? (hasIntro ? -1 : nil) else { return }
        // Reduce Motion: jump instead of scrolling (HIG Motion).
        withAnimation(animated && !reduceMotion ? .easeInOut(duration: 0.4) : nil) {
            proxy.scrollTo(current, anchor: .center)
        }
    }

    /// Instead of redrawing every frame, sleep until the next line is due.
    private func followClock() async {
        while !Task.isCancelled {
            let now = ContinuousClock.now
            let position = clock.position(at: now) + offset + WordTiming.leadIn
            let index = lyrics.index(at: position)
            if index != current {
                current = index
                if let index {
                    let lateMs = (position - lyrics.lines[index].time) * 1000
                    spikeLog.info("line \(index) shown \(lateMs, format: .fixed(precision: 1))ms after its time")
                }
            }
            // Paused, or past the last line: nothing to schedule until the clock changes.
            let next = (index ?? -1) + 1
            guard clock.isRunning, next < lyrics.lines.count else { return }
            let wait = lyrics.lines[next].time - position
            try? await Task.sleep(until: now + .seconds(wait), tolerance: .milliseconds(5))
        }
    }
}
