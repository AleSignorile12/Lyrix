import SwiftUI
import WidgetKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// MARK: - Vinyl: the record on a card of its own

/// The spinning record, as its own widget. In WidgetKit every timeline entry redraws the whole
/// widget, so a lyric change in the same widget cuts the record's turn short and it jumps with
/// the words. Here the timeline has spin steps only: nothing but the record ever moves, at one
/// steady pace. The lyrics widget keeps its own timeline, with lyric changes only.
nonisolated struct VinylEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    let degrees: Double
    let spinDuration: Double
}

struct VinylProvider: TimelineProvider {
    func placeholder(in context: Context) -> VinylEntry {
        let sample = WidgetSnapshot.preview
        return VinylEntry(date: .now, snapshot: sample,
                          degrees: WidgetSnapshot.vinylDegrees(atSongTime: sample.position), spinDuration: 0)
    }

    func getSnapshot(in context: Context, completion: @escaping (VinylEntry) -> Void) {
        let snapshot = context.isPreview ? WidgetSnapshot.preview : WidgetSnapshotStore.load()
        completion(VinylEntry(date: .now, snapshot: snapshot,
                              degrees: WidgetSnapshot.vinylDegrees(atSongTime: snapshot.songTime(at: .now)),
                              spinDuration: 0))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<VinylEntry>) -> Void) {
        let snapshot = WidgetSnapshotStore.load()
        let entries = snapshot.spinEntries(from: .now).map {
            VinylEntry(date: $0.date, snapshot: snapshot, degrees: $0.vinylDegrees, spinDuration: $0.spinDuration)
        }
        completion(Timeline(entries: entries, policy: snapshot.reloadPolicy(at: .now)))
    }
}

struct VinylWidgetView: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: VinylEntry

    private var isFullColor: Bool { renderingMode == .fullColor }

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            record(size: size)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(4)
        .widgetURL(WidgetSnapshotStore.deepLinkURL)
        .containerBackground(for: .widget) {
            if isFullColor { entry.snapshot.accent.darkSurface } else { Color.clear }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.snapshot.hasTrack
            ? "\(entry.snapshot.trackTitle), \(entry.snapshot.artist)" : "Nothing playing")
    }

    private func record(size: CGFloat) -> some View {
        let labelSize = size * 0.56
        let holeSize = size * 0.06
        return ZStack {
            Circle()
                .fill(isFullColor ? Color(red: 0.07, green: 0.07, blue: 0.08) : .white.opacity(0.10))
                .overlay(Circle().strokeBorder(.white.opacity(isFullColor ? 0.12 : 0.26), lineWidth: 1))
            // Grooves.
            ForEach([0.05, 0.11, 0.17, 0.215], id: \.self) { inset in
                Circle()
                    .strokeBorder(.white.opacity(isFullColor ? 0.07 : 0.13), lineWidth: 0.75)
                    .padding(size * inset)
            }
            label(size: labelSize)
                .frame(width: labelSize, height: labelSize)
                .clipShape(VinylHole(ratio: holeSize / labelSize), style: FillStyle(eoFill: true))
            Circle()
                .strokeBorder(.white.opacity(0.32), lineWidth: 1)
                .frame(width: holeSize, height: holeSize)
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(entry.degrees))
        // Each step turns for its whole length at one speed, ending as the next begins.
        .animation(entry.spinDuration > 0 ? .linear(duration: entry.spinDuration) : nil, value: entry.degrees)
    }

    @ViewBuilder private func label(size: CGFloat) -> some View {
        if let image = artwork {
            image.resizable().widgetAccentedRenderingMode(.fullColor).scaledToFill()
        } else {
            Circle().fill(isFullColor ? entry.snapshot.accent.color.opacity(0.75) : .white.opacity(0.18))
        }
    }

    private var artwork: Image? {
        #if os(macOS)
        return entry.snapshot.artworkJPEG.flatMap(NSImage.init(data:)).map { Image(nsImage: $0) }
        #else
        return WidgetCover.image(entry.snapshot.artworkJPEG).map { Image(uiImage: $0) }
        #endif
    }
}

#if os(iOS)
/// One decoded cover for the whole timeline. A timeline has up to 180 entries: a copy each is
/// more memory than iOS lets a widget use, and the widget then stays blank.
enum WidgetCover {
    private static var last: (data: Data, image: UIImage)?

    static func image(_ data: Data?) -> UIImage? {
        guard let data else { return nil }
        if let last, last.data == data { return last.image }
        guard let image = UIImage(data: data) else { return nil }
        last = (data, image)
        return image
    }
}
#endif

private nonisolated struct VinylHole: Shape {
    let ratio: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path(ellipseIn: rect)
        let w = rect.width * ratio, h = rect.height * ratio
        path.addEllipse(in: CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h))
        return path
    }
}

struct VinylWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshotStore.vinylWidgetKind, provider: VinylProvider()) { entry in
            VinylWidgetView(entry: entry)
        }
        .configurationDisplayName("Vinyl")
        .description("The record of the song playing, spinning on its own. Put it next to Synced Lyrics.")
        .supportedFamilies([.systemSmall])
        #if os(iOS)
        .disfavoredLocations([.carPlay], for: [.systemSmall])  // phone only
        #endif
    }
}
