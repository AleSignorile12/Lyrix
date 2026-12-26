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
    /// The song has run out and the app, asleep, can't know what came next.
    var hasEnded: Bool { snapshot.isFinished(at: date) }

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

    /// The big words: the line being sung, or a note while there are none (title and artist
    /// are already at the top). Before the first line, that line is under the note.
    var headline: String {
        if snapshot.isLyric(currentLine), !hasEnded { return currentLine }
        guard snapshot.hasTrack else { return currentLine }
        if hasEnded { return "Song ended" }
        return "♪"
    }

    /// The small line under it: what's sung next.
    var subline: String? {
        if !snapshot.hasTrack { return "Tap to open Lyrix" }
        if hasEnded { return "Tap ↻ for what's playing now" }
        if snapshot.isLyric(currentLine) || nextLine == snapshot.lines.first?.text { return nextLine.flatMap { $0.isEmpty ? nil : $0 } }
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
        if snapshot.isFinished(at: now) { Task { await LyricsActivityAttributes.endFinished() } }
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

// MARK: - Home Screen (small and medium) and Lock Screen views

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
            case .accessoryRectangular: lockScreenView
            default: smallView
            }
        }
        .widgetURL(WidgetSnapshotStore.deepLinkURL)
        .containerBackground(for: .widget) {
            if isFullColor && showsBackground { snapshot.accent.darkSurface } else { Color.clear }
        }
    }

    // In both sizes the top and the bottom have a fixed height and are always there: only the
    // words in between change, inside the space that's left.

    // Small: cover and title on top, the line in the middle, the time along the bottom.
    private var smallView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                coverArt(size: 24)
                Text(snapshot.hasTrack ? snapshot.trackTitle : "Lyrix")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
            }
            .frame(height: 24)
            lyric(size: 17, lines: 4)
            timeAndSync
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
                    Text(snapshot.artist.isEmpty ? " " : snapshot.artist)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .lineLimit(1)
                .frame(height: 30, alignment: .top)
                lyric(size: 17, lines: 2)
                controls
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            coverArt(size: 92)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // Lock Screen: title and update button on top, always in place; the line under them. Unlike
    // the Live Activity it has the whole song in advance, so it goes on with the app closed.
    private var lockScreenView: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(snapshot.hasTrack ? snapshot.trackTitle : "Lyrix")
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .opacity(0.75)
                Spacer(minLength: 0)
                Button(intent: IOSWidgetPlaybackIntent(action: "sync")) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 26, height: 18)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Update to the song playing now")
            }
            .frame(height: 18)
            Text(entry.headline)
                .font(.system(size: 16, weight: .heavy))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .contentTransition(.opacity)
                .widgetAccentable()
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Takes whatever space is left and never asks for more: long lines get smaller instead.
    private func lyric(size: CGFloat, lines: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(entry.headline)
                .font(.system(size: size, weight: .heavy))
                .foregroundStyle(.white)
                .lineLimit(lines)
                .minimumScaleFactor(0.6)
                .contentTransition(.opacity)
            if let next = entry.subline {
                Text(next)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .leading)
        .clipped()
        .accessibilityElement(children: .combine)
    }

    /// The time and the update button, always in the same place. The button is there while the
    /// song plays too: with the app asleep, a jump made in the player only shows after a tap.
    private var timeAndSync: some View {
        HStack(spacing: 10) {
            progressBar(height: 3)
                .opacity(snapshot.hasTrack && snapshot.duration > 0 ? 1 : 0)
            syncButton
        }
        .frame(height: 26)
    }

    /// Wakes the app in the background to ask the players what's on.
    private var syncButton: some View {
        Button(intent: IOSWidgetPlaybackIntent(action: "sync")) {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(.white.opacity(0.16), in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Update to the song playing now")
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

            timeAndSync
        }
        .frame(height: 26)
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
            if let image = WidgetCover.image(snapshot.artworkJPEG) {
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
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
        // Phone only: iOS would otherwise offer the small one in the car too.
        .disfavoredLocations([.carPlay], for: [.systemSmall])
    }
}
