import AppIntents
import MediaPlayer
import SwiftUI
import UIKit
import WidgetKit

// MARK: - Timeline Entry & Provider

struct LyricsPhoneEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    let previousLine: String?
    let currentLine: String
    let nextLine: String?
    let progress: Double
    /// Still playing at this entry's time (false once the song has run out).
    let isPlaying: Bool

    init(date: Date, snapshot: WidgetSnapshot, previous: String?, current: String, next: String?, progress: Double) {
        self.date = date
        self.snapshot = snapshot
        previousLine = previous
        currentLine = current
        nextLine = next
        self.progress = progress
        isPlaying = snapshot.isPlaying(at: date)
    }

    init(_ snapshot: WidgetSnapshot, at date: Date) {
        let active = snapshot.activeLines(at: date)
        self.init(date: date, snapshot: snapshot, previous: active.previous, current: active.current,
                  next: active.next, progress: snapshot.progress(at: date))
    }

    /// The big words: the line being sung; before the first line a note with the first line
    /// under it; after the last, the artist (the title is already at the top).
    var headline: String {
        if snapshot.isLyric(currentLine) { return currentLine }
        guard snapshot.hasTrack else { return currentLine }
        if !snapshot.lines.isEmpty, nextLine == snapshot.lines.first?.text { return "♪" }
        return snapshot.artist.isEmpty ? snapshot.trackTitle : snapshot.artist
    }

    /// The small line under it: what's sung next.
    var subline: String? {
        if snapshot.isLyric(currentLine) || headline == "♪" { return nextLine.flatMap { $0.isEmpty ? nil : $0 } }
        return nil
    }
}

struct LyricsPhoneProvider: TimelineProvider {
    func placeholder(in context: Context) -> LyricsPhoneEntry {
        LyricsPhoneEntry(.preview, at: WidgetSnapshot.preview.capturedAt)
    }

    func getSnapshot(in context: Context, completion: @escaping (LyricsPhoneEntry) -> Void) {
        let snapshot = context.isPreview ? WidgetSnapshot.preview : WidgetSnapshotStore.load()
        completion(LyricsPhoneEntry(snapshot, at: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LyricsPhoneEntry>) -> Void) {
        let now = Date()
        let snapshot = WidgetSnapshotStore.load()
        // Lyric changes only: the record spins in the Vinyl widget, so nothing here interrupts it.
        var entries = snapshot.scheduledEntries(from: now, maxEntries: 180).map { step in
            LyricsPhoneEntry(date: step.date, snapshot: snapshot, previous: step.previous, current: step.current,
                             next: step.next, progress: step.progress)
        }
        // The app is asleep in the background on the phone: when the song runs out, say so
        // (title, artist, a play button) instead of holding the last line as if still playing.
        if snapshot.isPlaying, snapshot.duration > 0 {
            let end = now.addingTimeInterval(max(0, snapshot.duration - snapshot.songTime(at: now)))
            if end > (entries.last?.date ?? now) { entries.append(LyricsPhoneEntry(snapshot, at: end)) }
        }
        completion(Timeline(entries: entries, policy: snapshot.reloadPolicy(at: now)))
    }
}

// MARK: - Home Screen views (small and medium)

struct LyricsPhoneWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    let entry: LyricsPhoneEntry

    private var isFullColor: Bool { renderingMode == .fullColor }
    private var snapshot: WidgetSnapshot { entry.snapshot }

    var body: some View {
        Group {
            switch family {
            case .systemMedium: mediumView
            default: smallView
            }
        }
        .widgetURL(WidgetSnapshotStore.deepLinkURL)
        .containerBackground(for: .widget) {
            if isFullColor && showsBackground { snapshot.accent.darkSurface } else { Color.clear }
        }
    }

    // Small: cover and title on top, the line in the middle, the time along the bottom.
    private var smallView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                coverArt(size: 24)
                Text(snapshot.hasTrack ? snapshot.trackTitle : "Lyrix")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            lyric(size: 17, lines: 4)
            Spacer(minLength: 0)
            if snapshot.hasTrack && snapshot.duration > 0 { progressBar(height: 3) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // Medium: title and artist on top, the line, the controls; the cover on the right.
    private var mediumView: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(snapshot.hasTrack ? snapshot.trackTitle : "Lyrix")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                    if snapshot.hasTrack && !snapshot.artist.isEmpty && entry.headline != snapshot.artist {
                        Text(snapshot.artist)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                lyric(size: 17, lines: 3)
                Spacer(minLength: 0)
                controls
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            coverArt(size: 92)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func lyric(size: CGFloat, lines: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.headline)
                .font(.system(size: size, weight: .heavy))
                .foregroundStyle(.white)
                .lineLimit(lines)
                .minimumScaleFactor(0.6)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
            if let next = entry.subline {
                Text(next)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var controls: some View {
        HStack(spacing: 14) {
            Button(intent: IOSWidgetPlaybackIntent(action: "previous")) {
                Image(systemName: "backward.fill").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Previous")

            Button(intent: IOSWidgetPlaybackIntent(action: "playPause")) {
                Image(systemName: entry.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(.white.opacity(0.16), in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(entry.isPlaying ? "Pause" : "Play")

            Button(intent: IOSWidgetPlaybackIntent(action: "next")) {
                Image(systemName: "forward.fill").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Next")

            if snapshot.hasTrack && snapshot.duration > 0 { progressBar(height: 3) }
        }
    }

    private func progressBar(height: CGFloat) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18))
                Capsule().fill(.white.opacity(0.85))
                    .frame(width: max(height, geo.size.width * min(max(entry.progress, 0), 1)))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    /// The album cover, flat. The spinning record has its own widget (Vinyl, in
    /// Shared/VinylWidget.swift): here lyric changes would cut every turn short.
    private func coverArt(size: CGFloat) -> some View {
        let radius = size * (size < 40 ? 0.22 : 0.12)
        return Group {
            if let data = snapshot.artworkJPEG, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .widgetAccentedRenderingMode(.fullColor)
                    .scaledToFill()
            } else {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(isFullColor ? snapshot.accent.color.opacity(0.75) : .white.opacity(0.18))
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.system(size: size * 0.38, weight: .bold))
                            .foregroundStyle(.white.opacity(0.9))
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(.white.opacity(isFullColor ? 0.10 : 0.22), lineWidth: 0.5))
        .accessibilityHidden(true)
    }
}

// MARK: - Widget Declaration & Bundle

struct LyricsPhoneWidget: Widget {
    let kind = WidgetSnapshotStore.iosWidgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LyricsPhoneProvider()) { entry in
            LyricsPhoneWidgetView(entry: entry)
        }
        .configurationDisplayName("Synced Lyrics")
        .description("The line being sung, in time with the song.")
        .supportedFamilies([.systemSmall, .systemMedium])
        // Phone only: iOS would otherwise offer the small one in the car too.
        .disfavoredLocations([.carPlay], for: [.systemSmall])
    }
}
