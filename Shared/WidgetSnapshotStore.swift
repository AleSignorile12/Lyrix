import Foundation
import WidgetKit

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
