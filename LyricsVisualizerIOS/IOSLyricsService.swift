import Foundation

/// Lightweight local-only LRC parser, disk cache, and LRCLIB lookup for the iOS companion app.
nonisolated enum IOSLyricsService {
    struct LRCLIBResponse: Decodable {
        var syncedLyrics: String?
        var plainLyrics: String?
        var instrumental: Bool?
    }

    static let userAgent = "LyricsVisualizer/0.1 (student project)"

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

    static func fetchLyrics(title: String, artist: String, duration: Double) async -> [WidgetLine] {
        let cacheKey = "\(title.lowercased())|\(artist.lowercased())|\(Int(duration.rounded()))"
        if let cached = loadCache(key: cacheKey) {
            return cached
        }

        #if OFFLINE_ONLY
        return []
        #else
        guard !title.isEmpty, duration > 0 else { return [] }
        var components = URLComponents(string: "https://lrclib.net/api/get")
        components?.queryItems = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist),
            URLQueryItem(name: "duration", value: String(Int(duration.rounded()))),
        ]
        guard let url = components?.url else { return [] }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return [] }
            let decoded = try JSONDecoder().decode(LRCLIBResponse.self, from: data)
            guard let synced = decoded.syncedLyrics else { return [] }
            let lines = parseLRC(synced)
            saveCache(lines, key: cacheKey)
            return lines
        } catch {
            return []
        }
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
