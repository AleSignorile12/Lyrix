import Foundation

// What we send to LRCLIB: only title, artist and duration (see the purpose string).
nonisolated extension LyricsQuery {
    /// Risk B2: "Song (feat. X)", "Song - Remastered 2009", "Volare (Nel blu…)" → "Song".
    /// Removes bracketed parts and anything after " - ".
    var cleanedTitle: String {
        var title = self.title.replacing(/\s*[\(\[][^\)\]]*[\)\]]/, with: "")
        if let dash = title.range(of: " - ") { title = String(title[..<dash.lowerBound]) }
        return title.trimmingCharacters(in: .whitespaces)
    }
}

nonisolated enum LyricsError: Error, Equatable {
    case rateLimited(retryAfter: Double?)  // 429: LRCLIB asks us to slow down (risk B6)
    case http(Int)                         // a server error
    case offline(String)                   // no connection, timeout…

    /// How long LRCLIB asked us to wait, if it did.
    var retryAfter: Double? {
        if case .rateLimited(let seconds) = self { seconds } else { nil }
    }
}

/// Fetches lyrics from https://lrclib.net. The only other network code is ArtworkLoader.
nonisolated struct LRCLIBClient: Sendable {
    /// Risk B3: within this, it's the same recording (LRCLIB's own `get` rule).
    static let durationTolerance = 2.0
    /// Measured 10 Dec: Spotify's lengths differ from LRCLIB's by 2–6 s for most songs,
    /// so ±2 s alone found almost nothing. Up to this, use the closest synced version
    /// and tell the user the timing may be slightly off.
    static let otherVersionTolerance = 10.0

    private let session: URLSession

    /// `protocolClasses` lets the unit tests answer requests without the network.
    init(protocolClasses: [AnyClass]? = nil) {
        let config = URLSessionConfiguration.ephemeral  // no cookies, no disk cache
        config.timeoutIntervalForRequest = 5            // risk B6
        config.httpAdditionalHeaders = ["User-Agent": "Lyrix/0.1 (student project)"]
        if let protocolClasses { config.protocolClasses = protocolClasses }
        session = URLSession(configuration: config)
    }

    /// Fallback chain: exact title → cleaned title → search, closest duration wins.
    /// The exact lookup may answer with a record that has no times while others do
    /// ("2 MUCH $", 26 Dec), so that one is only kept for when the search has nothing better.
    /// `@concurrent`: decoding runs off the main actor (risk E2).
    @concurrent func lyrics(for query: LyricsQuery) async throws(LyricsError) -> LyricsResult {
        var untimed: LyricsResult?
        if let found = try await get(query) {
            if found.isFinal { return found }
            untimed = found
        }
        let cleaned = query.cleanedTitle
        if cleaned != query.title, !cleaned.isEmpty {
            var simpler = query
            simpler.title = cleaned
            if let found = try await get(simpler) {
                if found.isFinal { return found }
                if untimed == nil || untimed == .notFound { untimed = found }
            }
        }
        let found = try await search(query, title: cleaned.isEmpty ? query.title : cleaned)
        if !found.isFinal, let untimed, untimed != .notFound { return untimed }
        return found
    }

    /// Risk B3: every search result, for "Choose Other Lyrics…". Closest length first,
    /// synced before plain at the same distance.
    @concurrent func candidates(for query: LyricsQuery) async throws(LyricsError) -> [LyricsCandidate] {
        let title = query.cleanedTitle.isEmpty ? query.title : query.cleanedTitle
        let url = endpoint("search", ["track_name": title, "artist_name": query.artist])
        guard let data = try await fetch(url),
              let records = try? JSONDecoder().decode([Record].self, from: data) else { return [] }
        let candidates = records.compactMap { record -> LyricsCandidate? in
            guard let id = record.id else { return nil }
            return LyricsCandidate(id: id, title: record.trackName ?? "?", artist: record.artistName ?? "?",
                                   album: record.albumName ?? "", duration: record.duration ?? 0,
                                   syncedLyrics: record.syncedLyrics?.nilIfEmpty,
                                   plainLyrics: record.plainLyrics?.nilIfEmpty,
                                   instrumental: record.instrumental ?? false)
        }
        return LyricsCandidate.sorted(candidates, near: query.duration)
    }

    private struct Record: Decodable {
        var id: Int?
        var trackName: String?
        var artistName: String?
        var albumName: String?
        var duration: Double?
        var instrumental: Bool?
        var plainLyrics: String?
        var syncedLyrics: String?

        var result: LyricsResult {
            if let lrc = syncedLyrics, !lrc.isEmpty { return .synced(lrc: lrc) }
            if instrumental == true { return .instrumental }
            if let text = plainLyrics, !text.isEmpty { return .plain(text) }
            return .notFound
        }
    }

    private func get(_ query: LyricsQuery) async throws(LyricsError) -> LyricsResult? {
        let url = endpoint("get", [
            "track_name": query.title,
            "artist_name": query.artist,
            "duration": String(Int(query.duration.rounded())),
        ])
        guard let data = try await fetch(url) else { return nil }  // 404
        let record = try? JSONDecoder().decode(Record.self, from: data)
        return record?.result
    }

    private func search(_ query: LyricsQuery, title: String) async throws(LyricsError) -> LyricsResult {
        let url = endpoint("search", ["track_name": title, "artist_name": query.artist])
        guard let data = try await fetch(url),
              let records = try? JSONDecoder().decode([Record].self, from: data) else { return .notFound }
        func difference(_ record: Record) -> Double { (record.duration ?? 0) - query.duration }
        let byCloseness = records.sorted { abs(difference($0)) < abs(difference($1)) }
        let synced = byCloseness.first { $0.syncedLyrics?.isEmpty == false }

        // 1. A synced version of the same recording.
        if let synced, abs(difference(synced)) <= Self.durationTolerance { return synced.result }
        // 2. A synced version of a slightly different version (radio edit, other master…).
        if let synced, let lrc = synced.syncedLyrics, abs(difference(synced)) <= Self.otherVersionTolerance {
            return .syncedOtherVersion(lrc: lrc, durationDifference: difference(synced))
        }
        // 3. Same recording, but plain lyrics or instrumental.
        if let close = byCloseness.first, abs(difference(close)) <= Self.durationTolerance { return close.result }
        return .notFound
    }

    private func endpoint(_ path: String, _ items: [String: String]) -> URL {
        var components = URLComponents(string: "https://lrclib.net/api/\(path)")!
        components.queryItems = items.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return components.url!
    }

    /// `Retry-After` is either seconds ("30") or an HTTP date. Capped at 10 minutes.
    static func seconds(retryAfter header: String?, now: Date = .now) -> Double? {
        guard let header = header?.trimmingCharacters(in: .whitespaces), !header.isEmpty else { return nil }
        if let seconds = Double(header) { return min(max(0, seconds), 600) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        guard let date = formatter.date(from: header) else { return nil }
        return min(max(0, date.timeIntervalSince(now)), 600)
    }

    /// Returns the body, nil for 404, or throws.
    private func fetch(_ url: URL) async throws(LyricsError) -> Data? {
        do {
            let (data, response) = try await session.data(from: url)
            let http = response as? HTTPURLResponse
            switch http?.statusCode ?? 0 {
            case 200: return data
            case 404: return nil
            case 429: throw LyricsError.rateLimited(retryAfter: Self.seconds(retryAfter: http?.value(forHTTPHeaderField: "Retry-After")))
            case let status: throw LyricsError.http(status)
            }
        } catch let error as LyricsError {
            throw error
        } catch {
            throw .offline(error.localizedDescription)
        }
    }
}

/// One LRCLIB search result the user can pick instead of the automatic match (B3).
nonisolated struct LyricsCandidate: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let artist: String
    let album: String
    let duration: Double
    let syncedLyrics: String?
    let plainLyrics: String?
    let instrumental: Bool

    var isSynced: Bool { syncedLyrics != nil }

    /// What choosing it means for a song of length `trackDuration`.
    func result(for trackDuration: Double) -> LyricsResult {
        let difference = duration - trackDuration
        if let lrc = syncedLyrics {
            return abs(difference) <= LRCLIBClient.durationTolerance
                ? .synced(lrc: lrc)
                : .syncedOtherVersion(lrc: lrc, durationDifference: difference)
        }
        if instrumental { return .instrumental }
        if let text = plainLyrics { return .plain(text) }
        return .notFound
    }

    static func sorted(_ candidates: [LyricsCandidate], near duration: Double) -> [LyricsCandidate] {
        candidates.sorted {
            let (a, b) = (abs($0.duration - duration), abs($1.duration - duration))
            if abs(a - b) >= 0.5 { return a < b }
            return $0.isSynced && !$1.isSynced
        }
    }
}

private nonisolated extension LyricsResult {
    /// Nothing better to look for.
    var isFinal: Bool {
        switch self {
        case .synced, .syncedOtherVersion, .instrumental: true
        case .plain, .notFound: false
        }
    }
}

nonisolated extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
