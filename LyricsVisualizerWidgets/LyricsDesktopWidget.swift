import AppIntents
import AppKit
import SwiftUI
import WidgetKit

// MARK: - Interactive Playback Intent

struct MacWidgetPlaybackIntent: AppIntent {
    static let title: LocalizedStringResource = "Control LyricsVisualizer Playback"

    @Parameter(title: "Action")
    var action: String

    init() { self.action = "playPause" }
    init(action: String) { self.action = action }

    func perform() async throws -> some IntentResult {
        if action == "playPause",
           let bundleID = WidgetSnapshotStore.load().providerBundleID,
           !bundleID.isEmpty,
           NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty,
           let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            _ = try? await NSWorkspace.shared.openApplication(at: appURL, configuration: config)
        }
        DistributedNotificationCenter.default().postNotificationName(
            WidgetSnapshotStore.commandNotification,
            object: action,
            userInfo: nil,
            deliverImmediately: true
        )
        return .result()
    }
}

// MARK: - Timeline Entry & Provider

struct LyricsDesktopEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    let previousLine: String?
    let currentLine: String
    let nextLine: String?
    let progress: Double
    let vinylDegrees: Double
    let spinDuration: Double
}

struct LyricsDesktopProvider: TimelineProvider {
    func placeholder(in context: Context) -> LyricsDesktopEntry {
        let sample = WidgetSnapshot.preview
        let active = sample.activeLines(at: sample.capturedAt)
        return LyricsDesktopEntry(
            date: .now, snapshot: sample,
            previousLine: active.previous, currentLine: active.current, nextLine: active.next,
            progress: sample.progress(at: sample.capturedAt),
            vinylDegrees: WidgetSnapshot.vinylDegrees(atSongTime: sample.songTime(at: sample.capturedAt)),
            spinDuration: 0
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (LyricsDesktopEntry) -> Void) {
        let snapshot = context.isPreview ? WidgetSnapshot.preview : WidgetSnapshotStore.load()
        let active = snapshot.activeLines(at: .now)
        completion(LyricsDesktopEntry(
            date: .now, snapshot: snapshot,
            previousLine: active.previous, currentLine: active.current, nextLine: active.next,
            progress: snapshot.progress(at: .now),
            vinylDegrees: WidgetSnapshot.vinylDegrees(atSongTime: snapshot.songTime(at: .now)),
            spinDuration: 0
        ))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LyricsDesktopEntry>) -> Void) {
        let now = Date()
        let snapshot = WidgetSnapshotStore.load()
        // Lyric changes only: the record spins in the Vinyl widget, so nothing here interrupts it.
        let entries = snapshot.scheduledEntries(from: now, maxEntries: 180).map { step in
            LyricsDesktopEntry(
                date: step.date, snapshot: snapshot,
                previousLine: step.previous, currentLine: step.current, nextLine: step.next,
                progress: step.progress,
                vinylDegrees: step.vinylDegrees,
                spinDuration: step.spinDuration
            )
        }
        let policy = snapshot.reloadPolicy(at: now)
        completion(Timeline(entries: entries, policy: policy))
    }
}

// MARK: - Dynamic-Lyrics inspired × Record-Sleeve Views

struct LyricsDesktopWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: LyricsDesktopEntry

    private var isFullColor: Bool { renderingMode == .fullColor }

    var body: some View {
        Group {
            switch family {
            case .systemMedium:
                mediumVinylBody
            default:
                smallSleeveBody
            }
        }
        .widgetURL(WidgetSnapshotStore.deepLinkURL)
        .containerBackground(for: .widget) {
            if isFullColor {
                entry.snapshot.accent.darkSurface
            } else {
                Color.clear
            }
        }
    }

    // Small: flat record-sleeve typography, full lyric visibility, thin progress hairline.
    private var smallSleeveBody: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                coverArt(size: 22)
                Text(entry.snapshot.hasTrack ? entry.snapshot.trackTitle : "LyricsVisualizer")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }

            Spacer(minLength: 2)

            Text(entry.currentLine)
                .font(.system(size: 15.5, weight: .heavy))
                .foregroundStyle(.white)
                .multilineTextAlignment(.leading)
                .lineLimit(4)
                .minimumScaleFactor(0.6)
                .fixedSize(horizontal: false, vertical: true)
                .id(entry.currentLine)
                .transition(.push(from: .bottom))
                .layoutPriority(2)

            if let next = entry.nextLine, !next.isEmpty, entry.currentLine.count <= 42 {
                Text(next)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }

            Spacer(minLength: 2)

            if entry.snapshot.hasTrack && entry.snapshot.duration > 0 {
                progressBar(height: 3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // Medium: album cover on the right + full lyric visibility & transport on the left.
    private var mediumVinylBody: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(entry.snapshot.hasTrack ? entry.snapshot.trackTitle.uppercased() : "LYRICSVISUALIZER")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.4)
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)
                    if !entry.snapshot.artist.isEmpty {
                        Text("– \(entry.snapshot.artist)")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.5))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 2)

                Text(entry.currentLine)
                    .font(.system(size: 16.5, weight: .heavy))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                    .minimumScaleFactor(0.62)
                    .fixedSize(horizontal: false, vertical: true)
                    .id(entry.currentLine)
                    .transition(.push(from: .bottom))
                    .layoutPriority(2)

                if let next = entry.nextLine, !next.isEmpty {
                    Text(next)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }

                Spacer(minLength: 2)

                HStack(spacing: 12) {
                    Button(intent: MacWidgetPlaybackIntent(action: "previous")) {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    .buttonStyle(.plain)

                    Button(intent: MacWidgetPlaybackIntent(action: "playPause")) {
                        Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(.white.opacity(0.16), in: .circle)
                    }
                    .buttonStyle(.plain)

                    Button(intent: MacWidgetPlaybackIntent(action: "next")) {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    .buttonStyle(.plain)

                    if entry.snapshot.hasTrack && entry.snapshot.duration > 0 {
                        progressBar(height: 3)
                            .padding(.leading, 2)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

            coverArt(size: 86)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func progressBar(height: CGFloat) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18))
                Capsule().fill(.white.opacity(0.85))
                    .frame(width: max(height, geo.size.width * entry.progress))
            }
        }
        .frame(height: height)
    }

    /// Dynamic-Lyrics inspired vinyl disc carrying the track's real cover art in its centre label.
    /// Adapts cleanly to macOS 26 Liquid Glass / accented mode so the outer ring never turns solid white.
    @ViewBuilder
    /// The album cover, flat. The spinning record has its own widget (Vinyl, in
    /// Shared/VinylWidget.swift): here lyric changes would cut every turn short.
    private func coverArt(size: CGFloat) -> some View {
        let radius = size * (size < 40 ? 0.22 : 0.12)
        return Group {
            if let data = entry.snapshot.artworkJPEG, let image = NSImage(data: data) {
                Image(nsImage: image)
                    .resizable()
                    .widgetAccentedRenderingMode(.fullColor)
                    .scaledToFill()
            } else {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(isFullColor ? entry.snapshot.accent.color.opacity(0.75) : .white.opacity(0.18))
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
    }
}


// MARK: - Widget Declaration & Bundle

struct LyricsDesktopWidget: Widget {
    let kind = WidgetSnapshotStore.macWidgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LyricsDesktopProvider()) { entry in
            LyricsDesktopWidgetView(entry: entry)
        }
        .configurationDisplayName("Synced Lyrics")
        .description("Record-sleeve synced lyrics, vinyl cover art, and playback controls on your macOS desktop.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct LyricsVisualizerWidgetsBundle: WidgetBundle {
    var body: some Widget {
        LyricsDesktopWidget()
        VinylWidget()
    }
}
