import AVFoundation
import MediaPlayer
import Observation
import SwiftUI
import UIKit
import WidgetKit

/// Follows whichever of Apple Music and Spotify is playing (or the built-in demo song) and
/// keeps the widgets and the Live Activity in step.
@Observable
final class IOSPlayerModel {
    static let shared = IOSPlayerModel()

    enum ActiveSource: String {
        case appleMusic = "Apple Music"
        case spotify = "Spotify"
        case demo = "Demo"
    }

    // MARK: What the screen shows

    private(set) var title = ""
    private(set) var artist = ""
    private(set) var album = ""
    private(set) var duration: Double = 0
    private(set) var position: Double = 0
    private(set) var isPlaying = false
    private(set) var lines: [WidgetLine] = []
    /// The line being sung. Changes only when the line does, so the lyrics redraw only then.
    private(set) var currentLine: Int?
    private(set) var isLoadingLyrics = false
    private(set) var artwork: UIImage?
    private(set) var accent: WidgetRGB = .fallback
    private(set) var activeSource: ActiveSource
    private(set) var spotifyState: SpotifyRemoteManager.State = .idle
    /// Asked in the welcome, or when Apple Music is chosen: never over something else.
    private(set) var appleMusicAccess = MPMediaLibrary.authorizationStatus()
    var appleMusicDenied: Bool { appleMusicAccess == .denied || appleMusicAccess == .restricted }
    var showsLiveActivity: Bool {
        didSet {
            UserDefaults.standard.set(showsLiveActivity, forKey: Self.liveActivityKey)
            if showsLiveActivity { live.appOpened(); syncLiveActivity(force: true) } else { endLiveActivity() }
        }
    }

    var hasTrack: Bool { !title.isEmpty }
    var isDemoMode: Bool { activeSource == .demo }

    // MARK: Inside

    private static let sourceKey = "followedPlayer"
    private static let liveActivityKey = "showsLiveActivity"

    @ObservationIgnored private let player = MPMusicPlayerController.systemMusicPlayer
    @ObservationIgnored private let spotify = SpotifyRemoteManager()
    @ObservationIgnored private let live = LiveActivityController()
    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var lyricsTask: Task<Void, Never>?
    /// LRCLIB couldn't be reached for this song: asked again when the app is opened.
    @ObservationIgnored private var lyricsFailed = false
    @ObservationIgnored private var artworkTask: Task<Void, Never>?
    @ObservationIgnored private var publishTask: Task<Void, Never>?

    /// Where the song was at a moment in time: the position in between is worked out from it.
    @ObservationIgnored private var anchorPosition = 0.0
    @ObservationIgnored private var anchorTime = Date()
    @ObservationIgnored private var trackKey = ""
    @ObservationIgnored private var spotifyURI = ""

    /// Picked by hand: stays until the other player starts something.
    @ObservationIgnored private var isPinned = false
    @ObservationIgnored private var sourceBeforeDemo: ActiveSource = .spotify
    @ObservationIgnored private var appleWasPlaying = false
    @ObservationIgnored private var spotifyWasPlaying = false
    @ObservationIgnored private var spotifyHasReported = false
    @ObservationIgnored private var lastPlayerCheck = Date.distantPast
    @ObservationIgnored private var lastSpotifyPoll = Date.distantPast
    /// Just after a command the players still report the old state: don't believe them yet.
    @ObservationIgnored private var ignoreReportsUntil = Date.distantPast
    /// Quiet tries at Spotify left before the app is opened again.
    @ObservationIgnored private var quietTriesLeft = 0
    @ObservationIgnored private var lastQuietTry = Date.distantPast

    @ObservationIgnored private var isInBackground = false
    @ObservationIgnored private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    @ObservationIgnored private var isWindingDown = false
    @ObservationIgnored private var pausedSince: Date?
    @ObservationIgnored private var published: WidgetSnapshot?
    @ObservationIgnored private var coverJPEG: Data?
    @ObservationIgnored private var lastActivityKey = ""
    @ObservationIgnored private var spinStep = 0
    @ObservationIgnored private var lastSpinSecond = -1

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.sourceKey).flatMap(ActiveSource.init(rawValue:))
        activeSource = saved ?? .spotify
        showsLiveActivity = UserDefaults.standard.object(forKey: Self.liveActivityKey) as? Bool ?? true
    }

    /// iOS sometimes launches the app by itself in the background. Nothing is known about the
    /// music then, so the widgets and the Lock Screen card must be left as they are.
    func startIfOpen() {
        if UIApplication.shared.applicationState != .background {
            start()
        } else {
            Task { await LyricsActivityAttributes.endFinished() }
        }
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        isInBackground = UIApplication.shared.applicationState == .background

        player.beginGeneratingPlaybackNotifications()
        for name in [Notification.Name.MPMusicPlayerControllerNowPlayingItemDidChange,
                     .MPMusicPlayerControllerPlaybackStateDidChange] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: player, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.checkPlayers() }
            })
        }
        observers.append(NotificationCenter.default.addObserver(
            forName: UIApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.appWillClose() } })

        spotify.onStateChanged = { [weak self] in self?.spotifyStateChanged($0) }
        spotify.onPlayerState = { [weak self] in self?.applySpotify($0) }
        spotify.onArtwork = { [weak self] uri, image in
            guard let self, self.activeSource == .spotify, self.spotifyURI == uri else { return }
            self.setArtwork(image)
        }

        catchUp()
        if activeSource == .appleMusic, UserDefaults.standard.bool(forKey: OnboardingView.seenKey) { requestAppleMusicAccess() }

        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                self?.tick()
            }
        }
    }

    /// Without this the first song only showed up after leaving the app and coming back.
    func requestAppleMusicAccess() {
        Task { [weak self] in
            let access = await MPMediaLibrary.requestAuthorization()
            guard let self else { return }
            let isNew = appleMusicAccess == .notDetermined && access == .authorized
            appleMusicAccess = access
            // Just allowed, and Spotify was never connected: Apple Music is the one to show.
            if isNew, activeSource == .spotify, spotifyState == .idle { selectProvider(.appleMusic) }
            checkPlayers()
        }
    }

    // MARK: - Choosing the player

    func selectProvider(_ provider: ActiveSource) {
        guard provider != activeSource, provider != .demo else { return }
        isPinned = true
        switchSource(to: provider)
        if provider == .spotify { spotify.connectQuietly() }  // never leaves the app
        if provider == .appleMusic, appleMusicAccess == .notDetermined { requestAppleMusicAccess() }
        checkPlayers()
    }

    func connectSpotify() {
        isPinned = true
        if activeSource != .spotify { switchSource(to: .spotify) }
        spotify.connectFromTap()
    }

    func openProviderApp() {
        guard let url = URL(string: activeSource == .spotify ? "spotify://" : "music://") else { return }
        UIApplication.shared.open(url)
    }

    func handleOpenURL(_ url: URL) { spotify.handleOpenURL(url) }

    private func switchSource(to source: ActiveSource) {
        activeSource = source
        if source != .demo { UserDefaults.standard.set(source.rawValue, forKey: Self.sourceKey) }
        clearTrack()
    }

    private func clearTrack() {
        lyricsTask?.cancel()
        artworkTask?.cancel()
        title = ""; artist = ""; album = ""
        duration = 0; position = 0
        isPlaying = false; isLoadingLyrics = false
        lines = []; currentLine = nil
        artwork = nil; coverJPEG = nil
        accent = .fallback
        trackKey = ""; spotifyURI = ""
        pausedSince = nil
        publishSoon()
    }

    /// Everything read again from scratch: at launch, and each time the app comes back.
    private func catchUp() {
        published = nil  // the widgets may have moved on without us: reload them once
        appleMusicAccess = MPMediaLibrary.authorizationStatus()  // it can change in Settings
        appleWasPlaying = false
        spotifyWasPlaying = false
        quietTriesLeft = 3
        lastQuietTry = .distantPast
        if spotify.state == .authorizing {
            spotify.checkAuthorizationReturned()
        } else if activeSource == .spotify {
            spotify.connectQuietly()
        }
        spotify.refreshPlayerState()
        checkPlayers()
        if lyricsFailed, hasTrack { loadLyrics() }
        publishSoon()
    }

    /// Reads Apple Music, and works out from it (and from whether another app is making sound)
    /// which player to follow.
    private func checkPlayers() {
        lastPlayerCheck = .now
        guard !isDemoMode else { return }
        let applePlaying = player.playbackState == .playing
        let appleStarted = applePlaying && !appleWasPlaying
        appleWasPlaying = applePlaying

        if spotify.isConnected {
            if Date().timeIntervalSince(lastSpotifyPoll) >= 2 {
                lastSpotifyPoll = .now
                spotify.refreshPlayerState()
            }
        } else if !applePlaying, AVAudioSession.sharedInstance().isOtherAudioPlaying,
                  quietTriesLeft > 0, Date().timeIntervalSince(lastQuietTry) > 8 {
            // Something is playing and it isn't Apple Music: see if it's Spotify.
            quietTriesLeft -= 1
            lastQuietTry = .now
            spotify.connectQuietly()
        }

        follow(appleStarted: appleStarted, spotifyStarted: false)
        if activeSource == .appleMusic { applyAppleMusic() }
    }

    private func follow(appleStarted: Bool, spotifyStarted: Bool) {
        let choice = PlaybackRules.follow(
            current: activeSource == .spotify ? .spotify : .appleMusic, pinned: isPinned,
            applePlaying: appleWasPlaying, spotifyPlaying: spotify.isConnected && spotifyWasPlaying,
            appleStarted: appleStarted, spotifyStarted: spotifyStarted)
        let source: ActiveSource = choice == .spotify ? .spotify : .appleMusic
        guard source != activeSource else { return }
        isPinned = false
        switchSource(to: source)
    }

    // MARK: - Reading the players

    private func applyAppleMusic() {
        guard let item = player.nowPlayingItem else {
            if hasTrack { clearTrack() }
            return
        }
        let title = item.title ?? "", artist = item.artist ?? "", length = item.playbackDuration
        let key = "\(title)|\(artist)|\(Int(length.rounded()))"
        let time = player.currentPlaybackTime
        apply(position: time.isFinite ? max(0, time) : 0, at: .now, playing: appleWasPlaying, isNewTrack: key != trackKey)
        guard key != trackKey else { return }
        setTrack(key: key, title: title, artist: artist, album: item.albumTitle ?? "", duration: length)
        loadAppleArtwork(item, key: key)
    }

    /// Apple Music often has no cover yet at the moment the song changes: ask a few times.
    private func loadAppleArtwork(_ item: MPMediaItem, key: String) {
        artworkTask = Task { [weak self] in
            for wait in [0, 0.5, 1.5, 3] {
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                guard !Task.isCancelled, let self, self.trackKey == key else { return }
                let current = self.player.nowPlayingItem ?? item
                if let image = current.artwork?.image(at: CGSize(width: 300, height: 300)) {
                    return self.setArtwork(image)
                }
            }
        }
    }

    private func applySpotify(_ state: SpotifyPlayerSnapshot) {
        // The first report only says what was already playing: that isn't a start.
        let started = state.isPlaying && !spotifyWasPlaying && spotifyHasReported
        spotifyHasReported = true
        spotifyWasPlaying = state.isPlaying
        guard !isDemoMode else { return }
        follow(appleStarted: false, spotifyStarted: started)
        guard activeSource == .spotify else { return }
        guard !state.title.isEmpty else {
            if hasTrack { clearTrack() }
            return
        }
        let key = "spotify|\(state.trackURI)"
        apply(position: state.position, at: state.capturedAt, playing: state.isPlaying, isNewTrack: key != trackKey)
        if key != trackKey {
            setTrack(key: key, title: state.title, artist: state.artist, album: state.album, duration: state.duration)
            spotifyURI = state.trackURI
        }
        if artwork == nil { spotify.fetchArtwork(for: state.trackURI) }
    }

    private func spotifyStateChanged(_ state: SpotifyRemoteManager.State) {
        spotifyState = state
        if state == .connected { spotifyHasReported = false }
        if case .failed = state {
            spotifyWasPlaying = false
            // Spotify is closed or asleep: what's on screen is no longer playing.
            if activeSource == .spotify { clearTrack() }
            checkPlayers()
        }
    }

    /// The time and play state a player reports. Small differences are left alone, so the
    /// lyrics don't twitch and the widgets aren't reloaded for nothing.
    private func apply(position reported: Double, at time: Date, playing: Bool, isNewTrack: Bool) {
        guard isNewTrack || Date() >= ignoreReportsUntil else { return }
        let drift = abs(reported - livePosition(at: time))
        guard isNewTrack || playing != isPlaying || drift > 0.25 else { return }
        anchor(reported, at: time, playing: playing)
        if !isNewTrack { publishSoon() }
    }

    private func anchor(_ position: Double, at time: Date = .now, playing: Bool) {
        anchorPosition = position
        anchorTime = time
        isPlaying = playing
        pausedSince = playing ? nil : (pausedSince ?? .now)
        self.position = livePosition()
        updateCurrentLine()
    }

    private func livePosition(at date: Date = .now) -> Double {
        let time = isPlaying ? anchorPosition + date.timeIntervalSince(anchorTime) : anchorPosition
        return duration > 0 ? min(max(0, time), duration) : max(0, time)
    }

    private func setTrack(key: String, title: String, artist: String, album: String, duration: Double) {
        lyricsTask?.cancel()
        artworkTask?.cancel()
        trackKey = key
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        position = livePosition()
        artwork = nil
        coverJPEG = nil
        accent = CoverColors.fallback(for: key)
        lines = []
        currentLine = nil
        publishSoon()
        loadLyrics()
    }

    private func loadLyrics() {
        let key = trackKey, title = title, artist = artist, duration = duration
        lyricsTask?.cancel()
        isLoadingLyrics = true
        lyricsFailed = false
        lyricsTask = Task { [weak self] in
            let found = await IOSLyricsService.fetchLyrics(title: title, artist: artist, duration: duration)
            guard !Task.isCancelled, let self, self.trackKey == key else { return }
            self.lines = found ?? []
            self.lyricsFailed = found == nil
            self.isLoadingLyrics = false
            self.updateCurrentLine()
            self.publishSoon()
        }
    }

    private func setArtwork(_ image: UIImage) {
        artwork = image
        coverJPEG = CoverColors.jpeg(image, side: 276)  // 92 pt, the largest one shown, at 3x
        accent = CoverColors.accent(from: image) ?? accent
        // Before the Live Activity is told about it, or it would look for a file not there yet.
        WidgetSnapshotStore.saveLiveActivityArtwork(CoverColors.jpeg(image, side: 96))
        publishSoon()
    }

    // MARK: - Demo

    func toggleDemo() {
        if isDemoMode {
            switchSource(to: sourceBeforeDemo)
            catchUp()
            return
        }
        sourceBeforeDemo = activeSource
        activeSource = .demo
        clearTrack()
        trackKey = "demo"
        title = "Paper Lanterns (Demo)"
        artist = "Lyrix"
        album = "Demo Session"
        duration = 28
        lines = IOSLyricsService.demoLines
        accent = WidgetRGB(r: 0.85, g: 0.36, b: 0.31)
        anchor(0, playing: true)
        if let image = DemoCover.png.flatMap(UIImage.init(data:)) { setArtwork(image) }
        publishSoon()
    }

    // MARK: - Controls

    func playPause() {
        let playing = !isPlaying
        switch activeSource {
        case .demo: break
        case .spotify:
            guard spotify.isConnected else { return spotify.connectQuietly() }
            spotify.togglePlayPause()
            spotifyWasPlaying = playing
        case .appleMusic:
            if playing { player.play() } else { player.pause() }
            appleWasPlaying = playing
        }
        // The button answers at once; the player confirms a moment later.
        ignoreReportsUntil = .now.addingTimeInterval(0.8)
        anchor(livePosition(), playing: playing)
        publishSoon()
    }

    func nextTrack() { skip(forward: true) }
    func previousTrack() { skip(forward: false) }

    private func skip(forward: Bool) {
        switch activeSource {
        case .demo:
            anchor(0, playing: isPlaying)
            publishSoon()
        case .spotify:
            guard spotify.isConnected else { return spotify.connectQuietly() }
            if forward { spotify.nextTrack() } else { spotify.previousTrack() }
        case .appleMusic:
            if forward { player.skipToNextItem() } else { player.skipToPreviousItem() }
        }
    }

    func seek(to time: Double) {
        let target = min(max(0, time), max(duration, 1))
        switch activeSource {
        case .demo: break
        case .spotify:
            guard spotify.isConnected else { return spotify.connectQuietly() }
            spotify.seek(to: target)
        case .appleMusic: player.currentPlaybackTime = target
        }
        ignoreReportsUntil = .now.addingTimeInterval(0.8)
        anchor(target, playing: isPlaying)
        publishSoon()
    }

    /// A button on a widget: iOS wakes the app in the background for it.
    func handleWidgetCommand(_ action: String) async {
        let wasStarted = isStarted
        start()
        isWindingDown = false  // awake again, for a little while
        if !wasStarted, isInBackground { live.adopt() }
        beginBackgroundTime()
        if wasStarted, action == "sync" || !spotify.isConnected { catchUp() }

        if activeSource == .spotify || spotify.state == .connecting {
            let ready = await spotify.waitUntilReady(timeout: 6)
            // Spotify can't be reached: never start Apple Music in its place.
            if !ready, activeSource == .spotify {
                published = nil
                return publishNow()
            }
        }
        switch action {
        case "playPause": playPause()
        case "next": nextTrack()
        case "previous": previousTrack()
        default: break
        }
        // Time for the player to change song, then for its cover and lyrics to arrive.
        try? await Task.sleep(for: .milliseconds(900))
        spotify.refreshPlayerState()
        checkPlayers()
        for _ in 0..<20 where isLoadingLyrics || !hasTrack { try? await Task.sleep(for: .milliseconds(150)) }
        published = nil
        publishNow()
    }

    // MARK: - Every moment

    private func tick() {
        let now = Date()
        if isPlaying {
            position = livePosition(at: now)
            updateCurrentLine()
            if isDemoMode, position >= duration {
                anchor(0, playing: true)
                publishSoon()
            }
        }
        if now.timeIntervalSince(lastPlayerCheck) >= 1 { checkPlayers() }
        if PlaybackRules.activityExpired(pausedSince: pausedSince, now: now) {
            endLiveActivity()
        } else {
            syncLiveActivity(force: false)
        }
        if isInBackground, UIApplication.shared.backgroundTimeRemaining < 7 { windDown() }
    }

    private func updateCurrentLine() {
        let time = position + 0.15
        let line = lines.lastIndex { $0.time <= time }
        if line != currentLine { currentLine = line }
    }

    // MARK: - Leaving and coming back

    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .active:
            isInBackground = false
            isWindingDown = false
            endBackgroundTime()
            isPinned = false
            live.appOpened()
            lastActivityKey = ""
            if isStarted { catchUp() } else { start() }
        case .background:
            isInBackground = true
            beginBackgroundTime()
            // The Home Screen is what's looked at now: give the widgets the very latest.
            publishNow()
        case .inactive:
            // Leaving: the island is about to show the card. A card it has never shown closes and
            // opens again at its first update, so that update must be there before it appears.
            if !isInBackground { syncLiveActivity(force: true) }
        default:
            break
        }
    }

    /// iOS gives about 30 seconds after leaving the app.
    private func beginBackgroundTime() {
        guard isInBackground, backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "FollowSong") { [weak self] in
            MainActor.assumeIsolated { self?.endBackgroundTime() }
        }
    }

    private func endBackgroundTime() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    /// About to be put to sleep: from here on nobody can tell the Live Activity what's playing.
    /// It stays, with what remains true without the app: the song and its time, not the lines.
    /// `isWindingDown` stays on until the app wakes up, so nothing puts a line back.
    private func windDown() {
        guard !isWindingDown, backgroundTask != .invalid else { return }
        isWindingDown = true
        Task {
            publishNow()
            let rest = restingCard()
            await live.rest(rest.state, until: rest.until)
            // Back in the app in the meantime: carry on as if nothing happened.
            if isInBackground {
                spotify.disconnect()
                endBackgroundTime()
            }
        }
    }

    /// What stays on show once the app no longer follows the song, and until when.
    private func restingCard() -> (state: LiveActivityController.State, until: Date?) {
        var state = activityState()
        state.isResting = true
        let until = PlaybackRules.restingUntil(isPlaying: isPlaying, position: livePosition(), duration: duration, now: .now)
        return (state, until)
    }

    /// Closed from the app switcher: the song goes on, so its card and the widgets do too.
    private func appWillClose() {
        isWindingDown = true
        publishNow()
        let rest = restingCard()
        LiveActivityController.restAllNow(last: rest.state, until: rest.until)
    }

    // MARK: - Widgets

    /// Several changes come together (song, cover, lyrics): reload the widgets once for all.
    private func publishSoon() {
        publishTask?.cancel()
        publishTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            self?.publishNow()
        }
    }

    private func publishNow() {
        publishTask?.cancel()
        // Don't blank the widgets while Spotify is still answering.
        if !hasTrack, activeSource == .spotify, spotify.state == .connecting { return }
        var snapshot = WidgetSnapshot.empty
        if hasTrack {
            snapshot = WidgetSnapshot(
                trackTitle: title, artist: artist, album: album, isPlaying: isPlaying,
                position: livePosition(), duration: duration, capturedAt: .now, offset: 0,
                lines: lines, accent: accent, artworkJPEG: coverJPEG)
        }
        if let published, snapshot.showsTheSame(as: published) { return }
        published = snapshot
        WidgetSnapshotStore.save(snapshot)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshotStore.iosWidgetKind)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshotStore.vinylWidgetKind)
        if hasTrack { syncLiveActivity(force: true) } else { endLiveActivity() }
    }

    // MARK: - Live Activity

    private func activityState() -> LiveActivityController.State {
        let line = currentLine.flatMap { lines.indices.contains($0) ? lines[$0].text : nil }
        let next = currentLine.map { $0 + 1 } ?? 0
        let now = Date(), time = livePosition(at: now)
        let begins = now.addingTimeInterval(-time)
        return LyricsActivityAttributes.ContentState(
            trackTitle: title,
            artist: artist,
            currentLine: line ?? title,
            nextLine: lines.indices.contains(next) ? lines[next].text : (line == nil && !artist.isEmpty ? artist : nil),
            isPlaying: isPlaying,
            progress: duration > 0 ? min(max(time / duration, 0), 1) : 0,
            accent: accent,
            sourceName: activeSource.rawValue,
            artworkKey: artwork == nil ? "" : trackKey,
            vinylDegrees: Double(spinStep) * 36,
            spinDuration: isPlaying ? 1 : 0,
            songStart: isPlaying && duration > 0 ? begins : nil,
            songEnd: isPlaying && duration > 0 ? begins.addingTimeInterval(duration) : nil)
    }

    /// One update a second to turn the record while it can be seen, plus one per line.
    private func syncLiveActivity(force: Bool) {
        guard showsLiveActivity, hasTrack, !isWindingDown else { return }
        guard !PlaybackRules.activityExpired(pausedSince: pausedSince, now: .now) else { return }
        let second = Int(position)
        if isPlaying, second != lastSpinSecond {
            lastSpinSecond = second
            spinStep += 1
        }
        // In the app itself nobody sees it: every few seconds is enough to keep it fresh.
        let beat = isInBackground ? spinStep : spinStep / 5
        let key = "\(trackKey)|\(currentLine ?? -1)|\(isPlaying)|\(artwork != nil)|\(lines.count)|\(beat)"
        guard force || key != lastActivityKey else { return }
        lastActivityKey = key
        live.show(activityState(), canStart: isPlaying && !isInBackground)
    }

    private func endLiveActivity() {
        guard live.isShowing else { return }
        lastActivityKey = ""
        Task { await live.end() }
    }
}
