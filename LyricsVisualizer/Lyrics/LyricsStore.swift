import Foundation
import Observation
import UniformTypeIdentifiers

/// Finds the lyrics for the current track: cache first, then LRCLIB.
/// A dropped `.lrc` file (Plan B, offline) replaces them and is remembered.
@Observable
final class LyricsStore {
    enum State: Equatable {
        case idle
        case loading
        case synced(SyncedLyrics)
        case plain(String)
        case instrumental
        case notFound
        case unsupported(String)  // ads, podcasts, streams without a duration (risk A7)
        case failed(String)
    }

    private(set) var state: State = .idle {
        didSet {
            guard state != oldValue else { return }
            if case .synced(let synced) = state { words = WordLyrics(synced) } else { words = nil }
            estimatedWords = words?.level == .line ? words : nil
            lyricsID += 1
        }
    }
    /// The word times as guessed from the line times; nil when the lyrics have real ones.
    private(set) var estimatedWords: WordLyrics?
    /// Goes up with every new lyrics, also for the same song.
    private(set) var lyricsID = 0
    /// The synced lyrics as timed words (owner requirement 3), built once per song.
    private(set) var words: WordLyrics?

    /// "Follow the singer" found better times for these lines.
    func retime(_ lines: [Int: WordLine]) {
        guard let words, estimatedWords != nil else { return }
        // In place, one line at a time: this runs a few times a second while singing.
        for (index, line) in lines where words.lines.indices.contains(index) && words.lines[index] != line {
            self.words!.lines[index] = line
        }
    }

    func restoreEstimates() {
        if let estimatedWords { words = estimatedWords }
    }

    private(set) var lookupMs: Double?
    private(set) var source = ""
    /// Shown under the header, e.g. when the lyrics are for another version.
    private(set) var note: String?
    /// This song's timing offset in seconds; positive shows lyrics earlier.
    private(set) var offset = 0.0
    /// For every song (Settings → Timing), in seconds: some setups (Bluetooth) are always late.
    var globalOffset = UserDefaults.standard.double(forKey: Pref.globalOffsetMs) / 1000 {
        didSet { UserDefaults.standard.set((globalOffset * 1000).rounded(), forKey: Pref.globalOffsetMs) }
    }
    static let globalOffsetRange = -0.5...0.5
    /// What every view adds to the clock.
    var totalOffset: Double { offset + globalOffset }

    var hasSyncedLyrics: Bool {
        if case .synced = state { true } else { false }
    }

    /// File → Open Lyrics File… sets this; the lyrics screen shows the Open panel.
    var isChoosingFile = false
    /// Lyrics → Choose Other Lyrics… sets this; the lyrics screen shows the picker.
    var isChoosingCandidate = false

    /// "Choose Other Lyrics…" needs a real song and the network.
    var canChooseOther: Bool {
        #if OFFLINE_ONLY
        false
        #else
        guard let query, query.duration > 0, !isDemo else { return false }
        return true
        #endif
    }

    /// The song lyrics are being shown for, for the picker's header.
    var currentQuery: LyricsQuery? { query }
    private var isDemo = false

    /// When the next automatic try after a failed lookup is due (risk B6).
    private(set) var nextRetry: Date?

    private let cache: LyricsCache
    private let client: LRCLIBClient
    /// Waits between automatic tries after a failure, unless LRCLIB says how long.
    private let retryDelays: [Double]

    init(cache: LyricsCache = LyricsCache(), client: LRCLIBClient = LRCLIBClient(),
         retryDelays: [Double] = [5, 20, 60]) {
        self.cache = cache
        self.client = client
        self.retryDelays = retryDelays
    }
    private let offsets = TimingOffsets()
    private var query: LyricsQuery?

    private var loadTask: Task<Void, Never>?
    private var followedTrack: TrackInfo?
    private var hasFollowed = false

    /// Any window calls this when the track changes. Does nothing if that track is
    /// already loaded or loading; a new track cancels the old lookup (and its retries).
    /// `force` reloads the same track ("Try Again").
    func follow(_ track: TrackInfo?, force: Bool = false) {
        guard force || !hasFollowed || track != followedTrack else { return }
        hasFollowed = true
        followedTrack = track
        loadTask?.cancel()
        loadTask = Task { await load(for: track) }
    }

    /// The lookup itself. Cancelling its task (a new track) stops it, waiting included.
    func load(for track: TrackInfo?) async {
        lookupMs = nil
        source = ""
        note = nil
        nextRetry = nil
        query = track.map(LyricsQuery.init)
        isDemo = track?.id == DemoSong.id
        offset = query.map(offsets.offset(for:)) ?? 0
        guard let track else { state = .idle; return }
        if let reason = Self.unsupportedReason(track) { state = .unsupported(reason); return }

        let query = LyricsQuery(track)
        let started = ContinuousClock.now
        if track.id == DemoSong.id {  // Demo mode: the app's own song, never a lookup
            show(.synced(lrc: DemoSong.lrc), from: "demo", since: started)
            return
        }
        state = .loading
        if let cached = await Self.cached(query, in: cache) {
            guard !Task.isCancelled else { return }
            show(cached, from: "cache", since: started)
            return
        }
        #if OFFLINE_ONLY
        // Plan B build (App Review 5.2.1): no LRCLIB, only cached and dropped .lrc lyrics.
        show(.notFound, from: "", since: started)
        #else
        // Risk B6: on failure, try again by itself a few times (5 s, 20 s, 60 s, or what
        // LRCLIB's Retry-After says). Changing track cancels this task and the waiting.
        for attempt in 0...retryDelays.count {
            do {
                let result = try await client.lyrics(for: query)
                guard !Task.isCancelled else { return }  // the track changed meanwhile
                nextRetry = nil
                await Self.save(result, query, in: cache)
                show(result, from: "LRCLIB", since: started)
                return
            } catch {
                guard !Task.isCancelled else { return }
                if let old = await Self.cached(query, in: cache, evenOld: true), old != .notFound {
                    show(old, from: "cache", since: started)  // better than an error
                    return
                }
                state = .failed(Self.message(for: error))
                appLog.error("lyrics lookup failed (try \(attempt + 1)): \(String(describing: error), privacy: .public)")
                guard attempt < retryDelays.count else { nextRetry = nil; return }
                let wait = error.retryAfter ?? retryDelays[attempt]
                nextRetry = .now + wait
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled else { return }
            }
        }
        #endif
    }

    private static func message(for error: LyricsError) -> String {
        switch error {
        case .rateLimited: "LRCLIB is busy right now."
        case .http(let status): "LRCLIB answered with error \(status)."
        case .offline: "Can't reach LRCLIB. Check your internet connection."
        }
    }

    /// Moves the lyrics earlier (positive) or later (negative), and remembers it for this song.
    func changeOffset(by delta: Double) {
        guard let query else { return }
        offset = TimingOffsets.adjusted(offset, by: delta)
        offsets.setOffset(offset, for: query)
    }

    func resetOffset() {
        guard let query else { return }
        offset = 0
        offsets.setOffset(0, for: query)
    }

    /// "Open .lrc file" by drag and drop: use it for this track and remember it.
    func useLRC(_ text: String, for track: TrackInfo) async -> Bool {
        guard !LRCParser.parse(text).lines.isEmpty else { return false }
        let result = LyricsResult.synced(lrc: text)
        await Self.save(result, LyricsQuery(track), in: cache)
        show(result, from: "your file", since: .now)
        return true
    }

    /// Search results for the current song (risk B3).
    func candidates() async throws(LyricsError) -> [LyricsCandidate] {
        guard let query else { return [] }
        return try await client.candidates(for: query)
    }

    /// Uses the lyrics the user picked and remembers the choice (it replaces the cache entry).
    func choose(_ candidate: LyricsCandidate) async {
        guard let query else { return }
        let result = candidate.result(for: query.duration)
        await Self.save(result, query, in: cache)
        show(result, from: "your choice", since: .now)
    }

    /// An `.lrc` file chosen in the Open panel or dropped on the window (Plan B).
    /// Returns a message for the user when it can't be used, nil when it worked.
    func openLyricsFile(_ url: URL, for track: TrackInfo) async -> String? {
        // Files from the Open panel are security-scoped in the sandbox.
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            return "“\(url.lastPathComponent)” couldn't be read as text."
        }
        guard await useLRC(text, for: track) else {
            return "“\(url.lastPathComponent)” has no timed lines. Synced lyrics files look like “[00:12.50] A line”."
        }
        return nil
    }

    /// Debug: made-up lines every 2.5 s whose text is their own timestamp, so you
    /// can check the highlight against the clock without real lyrics.
    func useTestLyrics(for track: TrackInfo) {
        let lrc = stride(from: 2.5, to: track.duration, by: 2.5).map { time in
            let stamp = String(format: "%02d:%05.2f", Int(time) / 60, time.truncatingRemainder(dividingBy: 60))
            return "[\(stamp)]Test line at \(stamp)"
        }.joined(separator: "\n")
        show(.synced(lrc: lrc), from: "test lines", since: .now)
    }

    private func show(_ result: LyricsResult, from source: String, since started: ContinuousClock.Instant) {
        note = nil
        switch result {
        case .synced(let lrc): state = .synced(LRCParser.parse(lrc))
        case .syncedOtherVersion(let lrc, let difference):
            state = .synced(LRCParser.parse(lrc))
            let seconds = Int(abs(difference).rounded())
            note = "These lyrics are for a version \(seconds) s \(difference > 0 ? "longer" : "shorter"), so the timing may be slightly off."
        case .plain(let text): state = .plain(text)
        case .instrumental: state = .instrumental
        case .notFound: state = .notFound
        }
        self.source = source
        lookupMs = (ContinuousClock.now - started).milliseconds
        appLog.info("lyrics \(String(describing: result).prefix(12), privacy: .public)… from \(source.isEmpty ? "-" : source, privacy: .public) in \(self.lookupMs ?? 0, format: .fixed(precision: 1))ms")
    }

    // Disk work runs off the main actor (risk E2).
    @concurrent private static func cached(_ query: LyricsQuery, in cache: LyricsCache,
                                                  evenOld: Bool = false) async -> LyricsResult? {
        cache.result(for: query, evenOld: evenOld)
    }

    @concurrent private static func save(_ result: LyricsResult, _ query: LyricsQuery, in cache: LyricsCache) async {
        cache.save(result, for: query)
    }

    private static func unsupportedReason(_ track: TrackInfo) -> String? {
        if track.id.hasPrefix("spotify:ad:") { return "An ad is playing." }
        if track.id.hasPrefix("spotify:episode:") { return "Podcasts don't have synced lyrics." }
        if track.duration <= 0 { return "This stream has no length, so lyrics can't be matched." }
        return nil
    }
}

nonisolated extension LyricsQuery {
    init(_ track: TrackInfo) {
        self.init(title: track.title, artist: track.artist, duration: track.duration)
    }
}

/// The kinds of files File → Open Lyrics File… accepts.
enum LyricsFile {
    static let types: [UTType] = [UTType(filenameExtension: "lrc") ?? .plainText, .plainText]
}
