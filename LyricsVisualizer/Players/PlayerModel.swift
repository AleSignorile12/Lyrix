import AppKit
import Observation

/// Running totals for the debug window.
struct SyncStats {
    var samples = 0                // readings compared without snapping
    var snaps = 0
    var absErrorSumMs = 0.0
    var absErrorMaxMs = 0.0
    var polls = 0
    var positionLatencySumMs = 0.0
    var positionLatencyMaxMs = 0.0
    var totalLatencySumMs = 0.0
    var totalLatencyMaxMs = 0.0

    var meanAbsErrorMs: Double { samples == 0 ? 0 : absErrorSumMs / Double(samples) }
    var meanPositionLatencyMs: Double { polls == 0 ? 0 : positionLatencySumMs / Double(polls) }
    var meanTotalLatencyMs: Double { polls == 0 ? 0 : totalLatencySumMs / Double(polls) }
}

@Observable
final class PlayerModel {
    enum Choice: String, CaseIterable, Identifiable {
        case auto = "Auto", spotify = "Spotify", music = "Music"
        var id: Self { self }
    }

    struct LogEntry: Identifiable {
        let id = UUID()
        let time = Date()
        let text: String
    }

    static let pollInterval = Duration.seconds(1)

    var choice: Choice = .auto
    private(set) var activeKind: PlayerKind?
    private(set) var running: [PlayerKind: Bool] = [:]
    private(set) var permission: [PlayerKind: PermissionStatus] = [:] {
        didSet {
            for kind in PlayerKind.allCases where permission[kind] != oldValue[kind] {
                appLog.info("permission \(kind.rawValue, privacy: .public): \(String(describing: self.permission[kind]), privacy: .public)")
            }
        }
    }
    private(set) var track: TrackInfo?
    private(set) var trackReadMs: Double?
    /// The current track's artwork (Music only for now) and the colour taken from it.
    private(set) var artwork: NSImage?
    /// Always set while a track plays: from the artwork, else made from the album name.
    var albumColor: AlbumColor.RGB? { coverColor.map { AlbumColor.guarded($0) } }
    /// The cover's main colour as it is, for the stage's field.
    private(set) var coverColor: AlbumColor.RGB?
    private(set) var clock = PlaybackClock() {
        didSet { if isPlaying != clock.isRunning { isPlaying = clock.isRunning } }
    }
    /// For the menus. `clock` changes with every reading, once a second, and a menu made again
    /// while it's open loses the pointer and closes its submenus.
    private(set) var isPlaying = false
    private(set) var lastSample: PositionSample?
    private(set) var lastErrorMs: Double?
    private(set) var lastSnapAt: ContinuousClock.Instant?
    private(set) var stats = SyncStats()
    private(set) var volume = 80.0
    private(set) var message: String?
    private(set) var log: [LogEntry] = []

    /// Demo mode: the built-in pretend player replaces Spotify and Music (risk F2).
    private(set) var isDemoOn = false

    private let demo: DemoSource
    private let artworkLoader = ArtworkLoader()
    /// Downloaded Spotify artwork by link, so an album isn't fetched again for each song.
    private var downloadedArtwork: [URL: Data] = [:]
    private var artworkTask: Task<Void, Never>?
    private let sources: [PlayerKind: any PlayerSource]

    init() {
        let demo = DemoSource()
        self.demo = demo
        sources = [.spotify: SpotifySource(), .music: MusicSource(), .demo: demo]
    }
    private var lastNotified: PlayerKind?
    private var isPolling = false
    private var nextPermissionCheck: [PlayerKind: Date] = [:]
    private var isLooping = false
    private var isObserving = false
    private var pollAgain = false
    private var volumeEditedAt = ContinuousClock.now - .seconds(10)
    private var lastVolumeRead = ContinuousClock.now - .seconds(10)

    // MARK: Main loop

    /// Runs for as long as the window is open (started from `.task`).
    /// Both windows start this; only the first call runs the loop.
    func run() async {
        guard !isLooping else { return }
        isLooping = true
        defer { isLooping = false }
        observeNotifications()
        while !Task.isCancelled {
            await poll()
            try? await Task.sleep(for: Self.pollInterval)
        }
    }

    /// Reads every player we may read, picks the active one and syncs the clock to it.
    func poll() async {
        guard !isPolling else { pollAgain = true; return }
        isPolling = true
        defer { isPolling = false }

        var samples: [PlayerKind: PositionSample] = [:]
        for kind in isDemoOn ? [.demo] : PlayerKind.realPlayers {
            running[kind] = kind == .demo || kind.isRunning
            // Never script an app that isn't running: it would launch it (risk A3).
            guard running[kind] == true else { permission[kind] = .notRunning; continue }
            guard let source = sources[kind] else { continue }
            if permission[kind] != .granted {
                if kind == .demo {
                    permission[kind] = .granted
                } else if Date.now >= nextPermissionCheck[kind] ?? .distantPast {
                    if let status = await AppleEventClient.quickPermission(kind.bundleID) {
                        permission[kind] = status
                    } else {
                        // Each hung check leaves a blocked thread behind, so not every second.
                        nextPermissionCheck[kind] = .now + 5
                        appLog.error("permission \(kind.rawValue, privacy: .public): macOS didn't answer, trying again")
                    }
                }
            }
            let chosen = kind == .demo || choice == .auto || choice.rawValue == kind.rawValue
            guard permission[kind] == .granted, chosen else { continue }
            do {
                samples[kind] = try await source.readPosition()
            } catch {
                handle(error, from: kind)
            }
        }

        await follow(pickActive(from: samples), samples: samples)

        if pollAgain {  // a notification arrived while we were busy
            pollAgain = false
            await poll()
        }
    }

    /// Risk A4: playing beats paused, paused beats stopped (no track).
    /// On a tie, the player that notified last wins, then the current one.
    private func pickActive(from samples: [PlayerKind: PositionSample]) -> PlayerKind? {
        func rank(_ state: PlaybackState) -> Int {
            switch state {
            case .playing: 3
            case .paused: 2
            case .unknown: 1  // e.g. Music fast forwarding
            case .stopped: 0
            }
        }
        guard let best = samples.values.map({ rank($0.state) }).max() else { return nil }
        let candidates = samples.filter { rank($0.value.state) == best }.map(\.key)
        for preferred in [lastNotified, activeKind] {
            if let preferred, candidates.contains(preferred) { return preferred }
        }
        return candidates.sorted { $0.rawValue < $1.rawValue }.first
    }

    private func follow(_ kind: PlayerKind?, samples: [PlayerKind: PositionSample]) async {
        guard let kind, let sample = samples[kind] else {
            if activeKind != nil { addLog("No player to follow") }
            activeKind = nil
            clock.stop()
            return
        }
        let switched = kind != activeKind
        if switched { activeKind = kind }  // the menus read it too
        let trackChanged = switched || sample.trackID != track?.id
        if trackChanged {
            await readTrack(of: kind)
            if !switched { addLog("Poll saw a new track (\(track?.title ?? "?"))") }
        }
        apply(sample, force: trackChanged)
        let now = ContinuousClock.now
        if trackChanged || (now - lastVolumeRead >= .seconds(3) && now - volumeEditedAt >= .seconds(2)) {
            lastVolumeRead = now
            if let source = sources[kind], let v = await source.readVolume() {
                volume = Double(v)
            }
        }
    }

    private func readTrack(of kind: PlayerKind) async {
        guard let source = sources[kind] else { return }
        let started = ContinuousClock.now
        do {
            track = try await source.readTrack()
            trackReadMs = (ContinuousClock.now - started).milliseconds
            message = nil
            await readArtwork(from: source, kind: kind)
            if let track {
                #if DEBUG  // song titles stay out of the system log in release builds
                appLog.info("track \(kind.rawValue, privacy: .public): \(track.title, privacy: .public) – \(track.artist, privacy: .public) rawDuration=\(track.rawDuration) read=\(self.trackReadMs ?? 0, format: .fixed(precision: 2))ms")
                #else
                appLog.info("track \(kind.rawValue, privacy: .public): \(track.title, privacy: .private) – \(track.artist, privacy: .private) rawDuration=\(track.rawDuration) read=\(self.trackReadMs ?? 0, format: .fixed(precision: 2))ms")
                #endif
            }
        } catch {
            track = nil
            artwork = nil
            coverColor = nil
            handle(error, from: kind)
        }
    }

    private func readArtwork(from source: any PlayerSource, kind: PlayerKind) async {
        artworkTask?.cancel()
        switch await source.readArtwork() {
        case .data(let data):
            showArtwork(NSImage(data: data), kind: kind)
        case .url(let url):
            if let data = downloadedArtwork[url] {
                showArtwork(NSImage(data: data), kind: kind)
                return
            }
            // The fallback colour now; the real artwork when it arrives. Never wait for
            // the network here: the clock sync waits for this function.
            showArtwork(nil, kind: kind)
            let trackID = track?.id
            artworkTask = Task {
                guard let data = await artworkLoader.load(url), !Task.isCancelled, track?.id == trackID else { return }
                if downloadedArtwork.count > 30 { downloadedArtwork = [:] }
                downloadedArtwork[url] = data
                showArtwork(NSImage(data: data), kind: kind)
            }
        case nil:
            showArtwork(nil, kind: kind)
        }
    }

    private func showArtwork(_ image: NSImage?, kind: PlayerKind) {
        artwork = image
        if kind == .demo {
            coverColor = AlbumColor.demo
        } else if let image = artwork?.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let color = AlbumColor.dominant(in: image) {
            coverColor = color
        } else if let track {
            coverColor = AlbumColor.fallback(for: track.album.isEmpty ? track.artist : "\(track.artist)|\(track.album)")
        }
    }

    /// Feeds one reading to the clock and updates the numbers on screen.
    private func apply(_ sample: PositionSample, force: Bool) {
        let wasRunning = clock.isRunning
        let result = clock.sync(to: sample, force: force)
        let errorMs = result.error * 1000
        lastSample = sample
        lastErrorMs = force ? nil : errorMs

        stats.polls += 1
        stats.positionLatencySumMs += sample.positionLatency.milliseconds
        stats.positionLatencyMaxMs = max(stats.positionLatencyMaxMs, sample.positionLatency.milliseconds)
        stats.totalLatencySumMs += sample.totalLatency.milliseconds
        stats.totalLatencyMaxMs = max(stats.totalLatencyMaxMs, sample.totalLatency.milliseconds)

        let sinceSnap = lastSnapAt.map { (sample.sampledAt - $0).seconds } ?? 0
        if result.snapped {
            stats.snaps += 1
            lastSnapAt = sample.sampledAt
            // A jump while playing, with no track change, is a seek in the player (risk C2).
            if !force, wasRunning, sample.state == .playing {
                addLog(String(format: "Jump of %+.2f s detected by polling (seek?)", -result.error))
            }
        } else if sample.state == .playing {
            stats.samples += 1
            stats.absErrorSumMs += abs(errorMs)
            stats.absErrorMaxMs = max(stats.absErrorMaxMs, abs(errorMs))
        }

        if clock.needsConfirmation {  // read again soon, once the player has really started moving
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                await poll()
            }
        }

        appLog.info("poll \(self.activeKind?.rawValue ?? "-", privacy: .public) state=\(sample.state.rawValue, privacy: .public) pos=\(sample.position, format: .fixed(precision: 3)) err=\(errorMs, format: .fixed(precision: 1))ms snapped=\(result.snapped) sinceSnap=\(sinceSnap, format: .fixed(precision: 1))s posLat=\(sample.positionLatency.milliseconds, format: .fixed(precision: 2))ms totalLat=\(sample.totalLatency.milliseconds, format: .fixed(precision: 2))ms")
    }

    // MARK: Permission

    /// Shows the Automation prompt (first time only). Call it when the user asks
    /// to follow a player, not at launch (HIG Privacy).
    func requestAccess(to kind: PlayerKind) async {
        guard let source = sources[kind] else { return }
        addLog("Asking for access to \(kind.rawValue)…")
        let started = ContinuousClock.now
        let status = await source.permission(ask: true)
        permission[kind] = status
        addLog("Access to \(kind.rawValue): \(status) (after \(String(format: "%.1f", (ContinuousClock.now - started).seconds)) s)")
        message = status == .denied ? PlayerError.permissionDenied.message : nil
        await poll()
    }

    /// Turns Demo mode on (the demo song starts from the top) or off.
    func setDemo(_ on: Bool) async {
        isDemoOn = on
        if on {
            await demo.restart()
        } else {
            await demo.stop()
            running[.demo] = false
            permission[.demo] = nil
        }
        addLog(on ? "Demo mode on" : "Demo mode off")
        await poll()
    }

    func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    enum Command { case playPause, nextTrack, previousTrack, seekForward, seek(Double), seekBy(Double), setVolume(Int) }

    /// Sends a playback command to the active player, then re-syncs right away.
    func send(_ command: Command) async {
        guard let kind = activeKind, let source = sources[kind] else { return }
        if case .setVolume(let level) = command {
            let clamped = min(max(level, 0), 100)
            volume = Double(clamped)
            volumeEditedAt = .now
            do { try await source.setVolume(clamped) } catch { handle(error, from: kind) }
            return
        }
        addLog("Sent \(command) to \(kind.rawValue)")
        do {
            switch command {
            case .playPause: try await source.playPause()
            case .nextTrack: try await source.nextTrack()
            case .previousTrack: try await source.previousTrack()
            case .seekForward: try await source.seek(to: clock.position() + 20)
            case .seek(let seconds): try await source.seek(to: seconds)
            case .seekBy(let delta):
                let upper = max((track?.duration ?? clock.position() + max(delta, 0)) - 1, 0)
                let wanted = min(max(clock.position() + delta, 0), upper)
                try await source.seek(to: wanted)
            case .setVolume: break
            }
        } catch {
            handle(error, from: kind)
        }
        await poll()
    }

    func resetStats() {
        stats = SyncStats()
    }

    private func handle(_ error: any Error, from kind: PlayerKind) {
        let playerError = error as? PlayerError ?? .noValue
        if playerError == .permissionDenied { permission[kind] = .denied }
        message = "\(kind.rawValue): \(playerError.message)"
        appLog.error("\(kind.rawValue, privacy: .public) error: \(String(describing: playerError), privacy: .public)")
    }

    // MARK: Notifications

    private func observeNotifications() {
        guard !isObserving else { return }
        isObserving = true
        let names: [(String, PlayerKind)] = [
            ("com.spotify.client.PlaybackStateChanged", .spotify),
            ("com.apple.Music.playerInfo", .music),
        ]
        let center = DistributedNotificationCenter.default()
        for (name, kind) in names {
            center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] note in
                let summary = Self.describe(note.userInfo)
                let keys = (note.userInfo?.keys.map { "\($0)" } ?? []).sorted().joined(separator: ", ")
                MainActor.assumeIsolated {
                    self?.received(kind, name: name, summary: summary, keys: keys)
                }
            }
        }
        addLog("Listening for Spotify and Music notifications")
    }

    private func received(_ kind: PlayerKind, name: String, summary: String, keys: String) {
        lastNotified = kind
        addLog("🔔 \(kind.rawValue): \(summary)")
        appLog.info("notification \(name, privacy: .public) userInfo: \(summary, privacy: .public) | all keys: \(keys, privacy: .public)")
        Task { await poll() }  // re-sync right away instead of waiting for the next tick
    }

    nonisolated private static func describe(_ userInfo: [AnyHashable: Any]?) -> String {
        guard let userInfo, !userInfo.isEmpty else { return "no userInfo" }
        let interesting = ["Player State", "Name", "Artist", "Track ID", "PersistentID", "Playback Position", "Duration", "Total Time"]
        let shown = interesting.compactMap { key in userInfo[key].map { "\(key)=\($0)" } }
        return "\(userInfo.count) keys: " + shown.joined(separator: ", ")
    }

    private func addLog(_ text: String) {
        log.append(LogEntry(text: text))
        if log.count > 100 { log.removeFirst(log.count - 100) }
    }
}
