import Foundation
import SwiftUI
import WidgetKit

/// Lightweight RGB colour carried across app and widget processes.
nonisolated struct WidgetRGB: Codable, Hashable, Sendable {
    var r: Double
    var g: Double
    var b: Double

    static let fallback = WidgetRGB(r: 0.16, g: 0.18, b: 0.28)

    var color: Color { Color(red: r, green: g, blue: b) }

    /// Perceived relative luminance (WCAG), 0…1.
    var luminance: Double {
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    /// Deep record-sleeve backdrop tinted by the album cover, always dark enough for ≥ 7:1 white ink.
    var darkSurface: Color {
        Color(red: r * 0.26 + 0.05, green: g * 0.26 + 0.05, blue: b * 0.26 + 0.06)
    }
}

/// One timed lyric line stored in the shared widget snapshot.
nonisolated struct WidgetLine: Codable, Hashable, Sendable {
    var time: Double
    var text: String
}

/// One scheduled moment in a widget timeline.
nonisolated struct WidgetTimelineStep: Hashable, Sendable {
    var date: Date
    var songTime: Double
    var stepDuration: Double
    var previous: String?
    var current: String
    var next: String?
    var progress: Double
    /// The record's angle: it changes on spin ticks only, never on a lyric change.
    var vinylDegrees: Double = 0
    /// How long the turn to `vinylDegrees` takes; 0 = no turn (lyric changes, first entry).
    var spinDuration: Double = 0
}

/// Shared playback + synced lyrics snapshot passed from the app to WidgetKit extensions
/// (macOS Desktop Widgets and iOS Home Screen Widgets).
nonisolated struct WidgetSnapshot: Codable, Hashable, Sendable {
    var trackTitle: String
    var artist: String
    var album: String
    var isPlaying: Bool
    var position: Double
    var duration: Double
    var capturedAt: Date
    var offset: Double
    var lines: [WidgetLine]
    var accent: WidgetRGB
    var artworkJPEG: Data?
    var providerBundleID: String? = nil

    static let empty = WidgetSnapshot(
        trackTitle: "",
        artist: "",
        album: "",
        isPlaying: false,
        position: 0,
        duration: 0,
        capturedAt: .distantPast,
        offset: 0,
        lines: [],
        accent: .fallback,
        artworkJPEG: nil
    )

    static let preview = WidgetSnapshot(
        trackTitle: "Paper Lanterns",
        artist: "LyricsVisualizer Demo",
        album: "Demo Session",
        isPlaying: true,
        position: 12,
        duration: 60,
        capturedAt: .now,
        offset: 0,
        lines: [
            WidgetLine(time: 0, text: "Every line stays right on beat"),
            WidgetLine(time: 6, text: "Floating quietly on your screen"),
            WidgetLine(time: 12, text: "Words light up as the melody moves"),
            WidgetLine(time: 18, text: "Ready on your desktop and your phone"),
        ],
        accent: WidgetRGB(r: 0.85, g: 0.36, b: 0.31),
        artworkJPEG: nil
    )

    var hasTrack: Bool { !trackTitle.isEmpty }

    /// Whether the song has run out by `date`. On the phone the app is asleep in the
    /// background, so nothing tells the widget the song ended: it works it out from here.
    func isFinished(at date: Date) -> Bool {
        hasTrack && isPlaying && duration > 0 && songTime(at: date) >= duration - 0.5
    }

    /// Playing at `date`, as far as the widget can tell.
    func isPlaying(at date: Date) -> Bool { isPlaying && !isFinished(at: date) }

    /// Whether the widget should ask again when its timeline runs out: only while the song is
    /// still going. Past its end the same saved song would come back, over and over.
    func reloadPolicy(at date: Date) -> TimelineReloadPolicy { isPlaying(at: date) ? .atEnd : .never }

    /// Whether `line` is a line of the lyrics rather than the song's title standing in
    /// (before the first line, after the last, or when there are no lyrics).
    func isLyric(_ line: String) -> Bool { hasTrack && !lines.isEmpty && line != trackTitle }

    /// Estimated playback time at `date`, including the song's timing offset.
    func songTime(at date: Date) -> Double {
        let raw = isPlaying ? position + max(0, date.timeIntervalSince(capturedAt)) : position
        let adjusted = raw + offset
        if duration > 0 {
            return min(max(0, adjusted), duration)
        }
        return max(0, adjusted)
    }

    func progress(at date: Date) -> Double {
        guard duration > 0 else { return 0 }
        return min(max(songTime(at: date) / duration, 0), 1)
    }

    /// Returns the previous, active, and upcoming lyric lines for `date`.
    func activeLines(at date: Date) -> (previous: String?, current: String, next: String?) {
        guard hasTrack else { return (nil, "Not Playing", nil) }
        guard !lines.isEmpty else { return (nil, trackTitle, artist.isEmpty ? nil : artist) }

        let t = songTime(at: date)
        if duration > 0, t >= duration - 0.5, let last = lines.last, t > last.time + 6 {
            return (nil, trackTitle, artist.isEmpty ? nil : artist)
        }

        // Binary search for the last line whose timestamp <= t.
        var lo = 0, hi = lines.count - 1, match = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lines[mid].time <= t {
                match = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }

        if match < 0 {
            return (nil, trackTitle, lines.first?.text)
        }
        let previous = match > 0 ? lines[match - 1].text : nil
        let current = lines[match].text
        let next = (match + 1 < lines.count) ? lines[match + 1].text : nil
        return (previous, current, next)
    }

    /// How fast the record turns.
    static let vinylDegreesPerSecond = 36.0
    /// How often the widget turns the record. macOS updates a widget about every 2 s at most
    /// (measured 17 Dec in a screen recording: asked for 1 s, it took every other tick and
    /// sat still in between). One turn every 2 s, animated linearly over the whole 2 s, ends
    /// just as the next begins: the record never stops.
    static let spinStep = 2.0

    /// The angle at a song time: it moves only on whole spin steps, so lyric changes in between
    /// keep it. Song time (not the wall clock) so a pause holds it.
    static func vinylDegrees(atSongTime time: Double, step: Double = spinStep) -> Double {
        ((max(time, 0) / step) + 1e-6).rounded(.down) * step * vinylDegreesPerSecond
    }

    /// The Vinyl widget's timeline: spin steps only, never a lyric change, so nothing
    /// interrupts a turn. Keeps going through intros, breaks and songs without lyrics.
    func spinEntries(from now: Date = .now, maxEntries: Int = 180, step: Double = WidgetSnapshot.spinStep) -> [WidgetTimelineStep] {
        var bare = self
        bare.lines = []
        return bare.scheduledEntries(from: now, maxEntries: maxEntries, spinStepSeconds: step)
    }

    /// Lead-in (seconds) to offset WidgetKit / chronod dispatch & render latency on the desktop and the phone.
    static let defaultRenderLeadIn: Double = 0.55

    /// Scheduled entries for a WidgetKit TimelineProvider (up to 120 entries),
    /// optionally adding intermediate `spinStepSeconds` ticks so the vinyl rotates smoothly
    /// between lyric changes, plus a clean end-of-song reset to the track title.
    func scheduledEntries(
        from now: Date = .now,
        maxEntries: Int = 120,
        leadIn: Double = WidgetSnapshot.defaultRenderLeadIn,
        spinStepSeconds: Double? = nil
    ) -> [WidgetTimelineStep] {
        let currentSongTime = songTime(at: now)
        let initial = activeLines(at: now.addingTimeInterval(leadIn))
        var result: [WidgetTimelineStep] = [
            WidgetTimelineStep(
                date: now,
                songTime: currentSongTime,
                stepDuration: 0,
                previous: initial.previous,
                current: initial.current,
                next: initial.next,
                progress: progress(at: now),
                vinylDegrees: Self.vinylDegrees(atSongTime: currentSongTime, step: spinStepSeconds ?? Self.spinStep)
            )
        ]

        guard hasTrack, isPlaying else { return result }

        let fallbackEnd = currentSongTime + Double(maxEntries) * (spinStepSeconds ?? 1.0)
        let endSongTime: Double
        if duration > 0 {
            endSongTime = max(duration, (lines.last?.time ?? 0) + 6)
        } else if let last = lines.last {
            endSongTime = last.time + 6
        } else {
            endSongTime = fallbackEnd
        }

        // Collect all upcoming lyric fire deltas.
        var lyricDeltas: [(delta: Double, index: Int)] = []
        for index in lines.indices {
            let delta = (lines[index].time - currentSongTime) - leadIn
            guard delta > 0.05 else { continue }
            lyricDeltas.append((delta, index))
        }

        if let step = spinStepSeconds, step >= 0.5 {
            // Two kinds of moments, kept apart so neither disturbs the other:
            // - spin ticks, on every whole `step` of song time: the vinyl turns one step;
            // - lyric changes, at their exact times: only the words change.
            // The vinyl's angle depends on whole seconds of song time alone (`vinylDegrees`),
            // so a lyric change between two ticks keeps the angle and the record never jumps
            // with the words. Pausing holds the angle; playing again carries on from there.
            let maxDelta = max(0, endSongTime - currentSongTime)
            var moments: [(delta: Double, isTick: Bool)] = []
            var tick = (currentSongTime / step).rounded(.down) + 1
            while moments.count < maxEntries {
                let delta = tick * step - currentSongTime
                guard delta < maxDelta - 0.1 else { break }
                if delta > 0.05 { moments.append((delta, true)) }
                tick += 1
            }
            let lastTick = moments.last?.delta ?? 0
            for item in lyricDeltas where item.delta <= lastTick {
                // A line falling right next to a tick rides on it (at most 0.12 s off):
                // the system merges renders that close anyway.
                guard !moments.contains(where: { $0.isTick && abs($0.delta - item.delta) < 0.12 }) else { continue }
                moments.append((item.delta, false))
            }
            moments.sort { $0.delta < $1.delta }
            var previousDate = now
            for moment in moments {
                guard result.count < maxEntries - 1 else { break }
                let fireDate = now.addingTimeInterval(moment.delta)
                let exactSongTime = currentSongTime + moment.delta
                let active = activeLines(at: fireDate.addingTimeInterval(leadIn))
                result.append(WidgetTimelineStep(
                    date: fireDate,
                    songTime: exactSongTime,
                    stepDuration: fireDate.timeIntervalSince(previousDate),
                    previous: active.previous,
                    current: active.current,
                    next: active.next,
                    progress: duration > 0 ? min(max(exactSongTime / duration, 0), 1) : 0,
                    vinylDegrees: Self.vinylDegrees(atSongTime: exactSongTime, step: step),
                    spinDuration: moment.isTick ? step : 0
                ))
                previousDate = fireDate
            }
        } else {
            guard !lines.isEmpty else { return result }
            for item in lyricDeltas {
                let fireDate = now.addingTimeInterval(item.delta)
                let prevDate = result.last?.date ?? now
                let exactDur = max(0.05, fireDate.timeIntervalSince(prevDate))
                let lineTime = lines[item.index].time
                let prevText = item.index > 0 ? lines[item.index - 1].text : nil
                let nextText = (item.index + 1 < lines.count) ? lines[item.index + 1].text : nil
                let prog = duration > 0 ? min(max(lineTime / duration, 0), 1) : 0
                result.append(WidgetTimelineStep(
                    date: fireDate,
                    songTime: lineTime,
                    stepDuration: exactDur,
                    previous: prevText,
                    current: lines[item.index].text,
                    next: nextText,
                    progress: prog,
                    vinylDegrees: Self.vinylDegrees(atSongTime: currentSongTime)
                ))
                if result.count >= maxEntries { break }
            }
        }

        // End-of-song reset so the final line doesn't sit frozen after the track finishes.
        if endSongTime > currentSongTime + 0.5, result.count < maxEntries {
            let endDate = now.addingTimeInterval(endSongTime - currentSongTime)
            if let lastScheduled = result.last, endDate.timeIntervalSince(lastScheduled.date) > 0.2 {
                result.append(WidgetTimelineStep(
                    date: endDate,
                    songTime: endSongTime,
                    stepDuration: max(0.05, endDate.timeIntervalSince(lastScheduled.date)),
                    previous: nil,
                    current: trackTitle,
                    next: artist.isEmpty ? nil : artist,
                    progress: 1,
                    vinylDegrees: Self.vinylDegrees(atSongTime: endSongTime, step: spinStepSeconds ?? Self.spinStep),
                    spinDuration: spinStepSeconds == nil ? 0 : min(spinStepSeconds!, max(0.05, endDate.timeIntervalSince(lastScheduled.date)))
                ))
            }
        }
        return result
    }
}

/// Persists `WidgetSnapshot` in the App Group shared container so app and widget extensions
/// stay in sync across processes.
nonisolated enum WidgetSnapshotStore {
    #if os(macOS)
    // macOS App Sandbox requires the Team ID prefix on App Group identifiers.
    static let appGroupID = "V3VQ48386G.com.alessandrosignorile.LyricsVisualizer"
    #else
    static let appGroupID = "group.com.alessandrosignorile.LyricsVisualizer"
    #endif

    static let macWidgetKind = "LyricsDesktopWidget"
    /// The old name stays: widgets already on a Home Screen are found by it.
    static let iosWidgetKind = "LyricsCarPlayWidget"
    /// The record on its own (Shared/VinylWidget.swift), on both platforms.
    static let vinylWidgetKind = "LyricsVinylWidget"
    static let fileName = "widget-snapshot.json"
    static let deepLinkURL = URL(string: "lyricsvisualizer://nowplaying")
    static let commandNotification = Notification.Name("com.alessandrosignorile.LyricsVisualizer.widgetCommand")

    static let liveArtFileName = "live-activity-art.jpg"

    static func fileURL(groupID: String = appGroupID) -> URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: groupID)?
            .appendingPathComponent(fileName)
    }

    static func liveActivityArtworkURL(groupID: String = appGroupID) -> URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: groupID)?
            .appendingPathComponent(liveArtFileName)
    }

    static func saveLiveActivityArtwork(_ jpeg: Data?) {
        if let target = liveActivityArtworkURL() {
            if let jpeg {
                try? jpeg.write(to: target, options: .atomic)
            } else {
                try? FileManager.default.removeItem(at: target)
            }
        } else if let defaults = UserDefaults(suiteName: appGroupID) {
            if let jpeg {
                defaults.set(jpeg, forKey: liveArtFileName)
            } else {
                defaults.removeObject(forKey: liveArtFileName)
            }
        }
    }

    static func loadLiveActivityArtwork() -> Data? {
        if let target = liveActivityArtworkURL(), let data = try? Data(contentsOf: target) {
            return data
        }
        return UserDefaults(suiteName: appGroupID)?.data(forKey: liveArtFileName)
    }

    static func save(_ snapshot: WidgetSnapshot, to url: URL? = nil) {
        let target = url ?? fileURL()
        guard let target else {
            if let data = try? JSONEncoder().encode(snapshot) {
                UserDefaults(suiteName: appGroupID)?.set(data, forKey: fileName)
            }
            return
        }
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: target, options: .atomic)
    }

    static func load(from url: URL? = nil) -> WidgetSnapshot {
        let target = url ?? fileURL()
        if let target,
           let data = try? Data(contentsOf: target),
           let decoded = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) {
            return decoded
        }
        if let data = UserDefaults(suiteName: appGroupID)?.data(forKey: fileName),
           let decoded = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) {
            return decoded
        }
        return .empty
    }
}
