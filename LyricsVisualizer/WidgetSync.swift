import AppKit
import Observation
import WidgetKit

/// Keeps macOS Desktop Widgets in sync with the active player and handles widget playback buttons.
final class WidgetSync {
    private struct SnapshotKey: Equatable {
        var trackID: String?
        var anchor: PlaybackClock.Anchor
        var hasArtwork: Bool
        var coverColor: AlbumColor.RGB?
        var lyricsID: Int
        var offset: Double
    }

    private let model: PlayerModel
    private let lyrics: LyricsStore
    private var lastReload = ContinuousClock.now - .seconds(10)
    private var pendingReloadTask: Task<Void, Never>?
    private var lastKey: SnapshotKey?
    private var observer: NSObjectProtocol?
    private var lastProviderBundleID: String?

    init(model: PlayerModel, lyrics: LyricsStore) {
        self.model = model
        self.lyrics = lyrics
        self.lastProviderBundleID = WidgetSnapshotStore.load().providerBundleID
    }

    func run() async {
        startCommandListener()
        defer { stopCommandListener() }

        // Observe track, clock anchor (play/pause/seek), artwork, lyrics state, and timing offset.
        // Deduplicate by SnapshotKey because mutating PlaybackClock.lastReading every 1s poll
        // notifies @Observable even when `clock.anchor` has not changed (which caused chronod throttling).
        for await key in Observations({
            SnapshotKey(
                trackID: self.model.track?.id,
                anchor: self.model.clock.anchor,
                hasArtwork: self.model.artwork != nil,
                coverColor: self.model.coverColor,
                lyricsID: self.lyrics.lyricsID,
                offset: self.lyrics.offset
            )
        }) {
            guard key != lastKey else { continue }
            lastKey = key
            publishSnapshot()
        }
    }

    private func publishSnapshot() {
        if let kind = model.activeKind, !kind.bundleID.isEmpty {
            lastProviderBundleID = kind.bundleID
        }

        guard let track = model.track else {
            var empty = WidgetSnapshot.empty
            empty.providerBundleID = lastProviderBundleID
            WidgetSnapshotStore.save(empty)
            reloadWidgets(force: true)
            return
        }

        let lines: [WidgetLine]
        if case .synced(let synced) = lyrics.state {
            lines = synced.lines
                .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                .map { WidgetLine(time: $0.time, text: $0.text) }
        } else {
            lines = []
        }

        let rgb = model.coverColor ?? AlbumColor.fallback(for: track.id)
        let jpeg = Self.thumbnailJPEG(from: model.artwork)
        // Capture position and timestamp together after image encoding so no encoding latency leaks into the anchor.
        let position = model.clock.position()
        let now = Date()
        let snapshot = WidgetSnapshot(
            trackTitle: track.shortTitle,
            artist: track.artist,
            album: track.album,
            isPlaying: model.clock.isRunning,
            position: position,
            duration: track.duration,
            capturedAt: now,
            offset: lyrics.offset,
            lines: lines,
            accent: WidgetRGB(r: rgb.r, g: rgb.g, b: rgb.b),
            artworkJPEG: jpeg,
            providerBundleID: lastProviderBundleID
        )
        WidgetSnapshotStore.save(snapshot)
        reloadWidgets(force: false)
    }

    private func reloadWidgets(force: Bool) {
        let now = ContinuousClock.now
        let minInterval: Duration = .milliseconds(250)
        let elapsed = now - lastReload

        if force || elapsed >= minInterval {
            pendingReloadTask?.cancel()
            pendingReloadTask = nil
            lastReload = now
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshotStore.macWidgetKind)
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshotStore.vinylWidgetKind)
            return
        }

        // Trailing coalesced reload: never drop the 300ms clock confirmation or late lyrics arrival.
        guard pendingReloadTask == nil else { return }
        let wait = minInterval - elapsed
        pendingReloadTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled, let self else { return }
            self.pendingReloadTask = nil
            self.lastReload = ContinuousClock.now
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshotStore.macWidgetKind)
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshotStore.vinylWidgetKind)
        }
    }

    private func startCommandListener() {
        guard observer == nil else { return }
        observer = DistributedNotificationCenter.default().addObserver(
            forName: WidgetSnapshotStore.commandNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let command = note.object as? String else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch command {
                case "playPause":
                    if self.model.activeKind != nil {
                        await self.model.send(.playPause)
                    } else if let bundleID = self.lastProviderBundleID ?? WidgetSnapshotStore.load().providerBundleID {
                        await self.reopenAndResume(bundleID: bundleID)
                    }
                case "next": await self.model.send(.nextTrack)
                case "previous": await self.model.send(.previousTrack)
                default: break
                }
            }
        }
    }

    private func stopCommandListener() {
        if let observer {
            DistributedNotificationCenter.default().removeObserver(observer)
            self.observer = nil
        }
    }

    /// Reopens the last music provider (Spotify / Music) when Resume is tapped after closing it,
    /// waits briefly for it to come up, and resumes playback.
    private func reopenAndResume(bundleID: String) async {
        if NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty,
           let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            _ = try? await NSWorkspace.shared.openApplication(at: appURL, configuration: config)
        }

        // Wait up to ~6 seconds for the reopened player to register with PlayerModel, then resume.
        for _ in 0..<15 {
            try? await Task.sleep(for: .milliseconds(400))
            await model.poll()
            if let kind = model.activeKind, kind.bundleID == bundleID {
                if !model.clock.isRunning {
                    await model.send(.playPause)
                }
                return
            }
        }
    }

    /// Downscales cover art to a tiny JPEG so the widget extension stays well within memory limits.
    private static func thumbnailJPEG(from image: NSImage?) -> Data? {
        guard let image else { return nil }
        let side: CGFloat = 160
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(side),
            pixelsHigh: Int(side),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
        guard let rep else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.72])
    }
}
