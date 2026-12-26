import Foundation

/// Lightweight local-only LRC parser and disk cache for the iOS companion app.
nonisolated enum IOSLyricsService {
    static let demoLines: [WidgetLine] = [
        WidgetLine(time: 0.0, text: "Tap play and watch each line stay in time"),
        WidgetLine(time: 4.5, text: "Synced locally right on your iPhone"),
        WidgetLine(time: 9.0, text: "Add the lyrics widget to your Home Screen"),
        WidgetLine(time: 13.5, text: "Clean bold type you can read at a glance"),
        WidgetLine(time: 18.0, text: "Works with Apple Music or this built-in demo"),
        WidgetLine(time: 23.0, text: "No accounts, no server, just your music"),
    ]

    static func parseLRC(_ raw: String) -> [WidgetLine] {
        let pattern = /\[(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?\]/
        var parsed: [WidgetLine] = []

        for rawLine in raw.components(separatedBy: .newlines) {
            let matches = rawLine.matches(of: pattern)
            guard !matches.isEmpty else { continue }
            var text = rawLine
            for m in matches.reversed() {
                text.removeSubrange(m.range)
            }
            // Strip inline word tags <mm:ss.xx> if present
            text = text.replacing(/<\d{1,2}:\d{2}(?:[.:]\d{1,3})?>/, with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, !isBreakNote(text) else { continue }

            for m in matches {
                let mins = Double(m.output.1) ?? 0
                let secs = Double(m.output.2) ?? 0
                let fracStr = m.output.3.map(String.init) ?? "0"
                let divisor = fracStr.count == 3 ? 1000.0 : fracStr.count == 2 ? 100.0 : 10.0
                let frac = (Double(fracStr) ?? 0) / divisor
                parsed.append(WidgetLine(time: mins * 60 + secs + frac, text: text))
            }
        }
        return parsed.sorted { $0.time < $1.time }
    }

    private static func isBreakNote(_ text: String) -> Bool {
        let lower = text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "()[] "))
        return lower == "instrumental" || lower == "♪" || lower == "♫" || lower == "music"
    }

    /// The same search as on the Mac. Empty: the song has no synced lyrics. Nil: couldn't ask.
    static func fetchLyrics(title: String, artist: String, duration: Double) async -> [WidgetLine]? {
        let query = LyricsQuery(title: title, artist: artist, duration: duration)
        if let cached = loadCache(key: query.storageKey), !cached.isEmpty { return cached }
        #if OFFLINE_ONLY
        return []
        #else
        guard !title.isEmpty, duration > 0 else { return [] }
        let client = LRCLIBClient()
        for wait in [0.0, 2, 5, 15] {
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled else { return nil }
            do {
                switch try await client.lyrics(for: query) {
                case .synced(let lrc), .syncedOtherVersion(let lrc, _):
                    let lines = parseLRC(lrc)
                    if !lines.isEmpty { saveCache(lines, key: query.storageKey) }
                    return lines
                case .plain, .instrumental, .notFound:
                    return []
                }
            } catch {
                // LRCLIB asks for a pause: longer than the next wait isn't worth holding on for.
                if let pause = error.retryAfter { try? await Task.sleep(for: .seconds(min(pause, 15))) }
            }
        }
        return nil
        #endif
    }

    private static func cacheFile(for key: String) -> URL? {
        guard let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let folder = dir.appendingPathComponent("LyricsCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let safe = Data(key.utf8).base64EncodedString().replacingOccurrences(of: "/", with: "_")
        return folder.appendingPathComponent("\(safe).json")
    }

    private static func loadCache(key: String) -> [WidgetLine]? {
        guard let url = cacheFile(for: key),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode([WidgetLine].self, from: data)
    }

    private static func saveCache(_ lines: [WidgetLine], key: String) {
        guard let url = cacheFile(for: key),
              let data = try? JSONEncoder().encode(lines) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
