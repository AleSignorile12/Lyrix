import ActivityKit
import MediaPlayer
import Observation
import SwiftUI
import UIKit
import WidgetKit

/// Follows Apple Music playback on iPhone (or the built-in Demo song) and syncs
/// live snapshots to the iOS Home Screen widgets.
@Observable
final class IOSPlayerModel {
    static let shared = IOSPlayerModel()

    enum ActiveSource: String {
        case appleMusic = "Apple Music"
        case spotify = "Spotify"
        case demo = "Demo"
    }

    var title = ""
    var artist = ""
    var album = ""
    var duration: Double = 0
    var position: Double = 0
    var isPlaying = false
    var isDemoMode = false
    var isSpotifyConnected = false
    var spotifyStatusMessage: String?
    var activeSource: ActiveSource = .spotify
    var isLoadingLyrics = false
    var lines: [WidgetLine] = []
    var artwork: UIImage?
    var accent: WidgetRGB = .fallback

    private let player = MPMusicPlayerController.systemMusicPlayer
    private let spotify = SpotifyRemoteManager()
    private var isStarted = false
    private var lastTrackKey = ""
    private var lastSpotifyURI = ""
    private var spotifyAnchorTime = Date()
    private var spotifyAnchorPos: Double = 0
    private var lastSpotifyPoll = Date.distantPast
    private var lastPublishedPos: Double = 0
    private var lastPublishedAt: Date = .distantPast
    private var demoAnchorTime = Date()
    private var demoAnchorPos: Double = 0
    private var observers: [NSObjectProtocol] = []
    private var lyricsTask: Task<Void, Never>?
    private var tickTask: Task<Void, Never>?
    private var liveActivityTimerTask: Task<Void, Never>?
    private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    private var lastActivityKey = ""
    private var liveSpinStep: Int = 0

    var hasTrack: Bool { !title.isEmpty }

    func start() {
        guard !isStarted else { return }
        isStarted = true

        IOSWidgetCommandRouter.handler = { [weak self] action in
            await self?.handleWidgetCommand(action)
        }

        player.beginGeneratingPlaybackNotifications()
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: .MPMusicPlayerControllerNowPlayingItemDidChange,
            object: player,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refreshFromAppleMusic() }
        })
        observers.append(center.addObserver(
            forName: .MPMusicPlayerControllerPlaybackStateDidChange,
            object: player,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refreshFromAppleMusic() }
        })

        spotify.onConnectionChanged = { [weak self] connected, message in
            guard let self else { return }
            self.isSpotifyConnected = connected
            self.spotifyStatusMessage = message
            if connected {
                self.isDemoMode = false
                self.activeSource = .spotify
            }
        }
        spotify.onPlayerState = { [weak self] state in
            self?.applySpotifyState(state)
        }
        spotify.onArtwork = { [weak self] uri, image in
            guard let self, self.activeSource == .spotify, self.lastSpotifyURI == uri else { return }
            self.artwork = image
            self.accent = Self.extractAccent(from: image) ?? self.accent
            self.publishWidgetSnapshot()
        }

        refreshFromAppleMusic()

        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                self?.tick()
            }
        }
    }

    func selectProvider(_ provider: ActiveSource) {
        switch provider {
        case .appleMusic:
            isDemoMode = false
            disconnectSpotify()
        case .spotify:
            connectSpotify()
        case .demo:
            if !isDemoMode { toggleDemo() }
        }
    }

    func openProviderApp() {
        let urlString: String
        switch activeSource {
        case .spotify: urlString = "spotify://"
        case .appleMusic, .demo: urlString = "music://"
        }
        if let url = URL(string: urlString) {
            UIApplication.shared.open(url)
        }
    }

    func connectSpotify() {
        isDemoMode = false
        if activeSource != .spotify {
            activeSource = .spotify
            lastTrackKey = ""
            title = ""
            artist = ""
            album = ""
            duration = 0
            position = 0
            isPlaying = false
            lines = []
            artwork = nil
            accent = .fallback
        }
        spotify.connectOrAuthorize()
    }

    func disconnectSpotify() {
        spotify.disconnect()
        activeSource = .appleMusic
        lastTrackKey = ""
        refreshFromAppleMusic()
    }

    func handleOpenURL(_ url: URL) {
        _ = spotify.handleOpenURL(url)
    }

    func handleWidgetCommand(_ action: String) async {
        start()
        if activeSource == .spotify, !isSpotifyConnected {
            spotify.reconnectIfNeeded()
            try? await Task.sleep(for: .milliseconds(350))
        }
        switch action {
        case "playPause": playPause()
        case "next": nextTrack()
        case "previous": previousTrack()
        default: break
        }
        try? await Task.sleep(for: .milliseconds(350))
        if activeSource == .spotify {
            spotify.refreshPlayerState()
        } else if activeSource == .appleMusic {
            refreshFromAppleMusic()
        }
    }

    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .active:
            endBackgroundTaskIfNeeded()
            if activeSource == .spotify {
                spotify.reconnectIfNeeded()
                spotify.refreshPlayerState()
            } else if activeSource == .appleMusic {
                refreshFromAppleMusic()
            }
        case .background:
            if hasTrack && isPlaying {
                beginShortBackgroundTask()
                ensureLiveActivityLoop()
            } else {
                spotify.disconnectForBackground()
            }
        default:
            break
        }
    }

    private func beginShortBackgroundTask() {
        guard backgroundTaskID == .invalid else { return }
        backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "LyricsLiveActivitySync") { [weak self] in
            Task { @MainActor [weak self] in
                self?.spotify.disconnectForBackground()
                self?.endBackgroundTaskIfNeeded()
            }
        }
    }

    private func endBackgroundTaskIfNeeded() {
        guard backgroundTaskID != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTaskID)
        backgroundTaskID = .invalid
    }

    func toggleDemo() {
        isDemoMode.toggle()
        if isDemoMode {
            activeSource = .demo
            title = "Paper Lanterns (Demo)"
            artist = "LyricsVisualizer"
            album = "Demo Session"
            duration = 28
            demoAnchorPos = 0
            demoAnchorTime = .now
            position = 0
            isPlaying = true
            artwork = nil
            accent = WidgetRGB(r: 0.85, g: 0.36, b: 0.31)
            lines = IOSLyricsService.demoLines
            isLoadingLyrics = false
            publishWidgetSnapshot()
        } else {
            lastTrackKey = ""
            if isSpotifyConnected {
                activeSource = .spotify
            } else {
                activeSource = .appleMusic
                refreshFromAppleMusic()
            }
        }
    }

    func playPause() {
        if isDemoMode {
            if isPlaying {
                demoAnchorPos = position
                isPlaying = false
            } else {
                demoAnchorTime = .now
                isPlaying = true
            }
            publishWidgetSnapshot()
            return
        }
        if activeSource == .spotify && isSpotifyConnected {
            spotify.togglePlayPause()
            return
        }
        if player.playbackState == .playing {
            player.pause()
        } else {
            player.play()
        }
        refreshFromAppleMusic()
    }

    func nextTrack() {
        if isDemoMode {
            demoAnchorPos = 0
            demoAnchorTime = .now
            position = 0
            publishWidgetSnapshot()
            return
        }
        if activeSource == .spotify && isSpotifyConnected {
            spotify.nextTrack()
            return
        }
        player.skipToNextItem()
        refreshFromAppleMusic()
    }

    func previousTrack() {
        if isDemoMode {
            demoAnchorPos = 0
            demoAnchorTime = .now
            position = 0
            publishWidgetSnapshot()
            return
        }
        if activeSource == .spotify && isSpotifyConnected {
            spotify.previousTrack()
            return
        }
        player.skipToPreviousItem()
        refreshFromAppleMusic()
    }

    func seek(to time: Double) {
        let clamped = min(max(0, time), max(duration, 1))
        if isDemoMode {
            demoAnchorPos = clamped
            demoAnchorTime = .now
            position = clamped
            publishWidgetSnapshot()
            return
        }
        if activeSource == .spotify && isSpotifyConnected {
            spotifyAnchorPos = clamped
            spotifyAnchorTime = .now
            position = clamped
            spotify.seek(to: clamped)
            publishWidgetSnapshot()
            return
        }
        player.currentPlaybackTime = clamped
        position = clamped
        publishWidgetSnapshot()
    }

    func activeLineIndex(leadIn: Double = 0) -> Int? {
        guard !lines.isEmpty else { return nil }
        let t = position + leadIn
        var match: Int?
        for (idx, line) in lines.enumerated() where line.time <= t {
            match = idx
        }
        return match
    }

    private func tick() {
        if isDemoMode {
            guard isPlaying else { return }
            let elapsed = Date().timeIntervalSince(demoAnchorTime)
            let nextPos = demoAnchorPos + elapsed
            if nextPos >= duration {
                demoAnchorPos = 0
                demoAnchorTime = .now
                position = 0
                publishWidgetSnapshot()
            } else {
                position = nextPos
                syncLiveActivity(force: false)
            }
            return
        }

        if activeSource == .spotify {
            guard isSpotifyConnected else { return }
            let now = Date()
            if isPlaying {
                let elapsed = now.timeIntervalSince(spotifyAnchorTime)
                position = min(max(0, spotifyAnchorPos + elapsed), max(duration, 1))
                syncLiveActivity(force: false)
            }
            // Poll Spotify every 2 s as a safety net so natural track changes are never missed.
            if now.timeIntervalSince(lastSpotifyPoll) >= 2.0 {
                lastSpotifyPoll = now
                spotify.refreshPlayerState()
            }
            return
        }

        guard activeSource == .appleMusic else { return }

        // Always verify whether Apple Music's nowPlayingItem changed (notifications can be dropped).
        let currentKey: String
        if let item = player.nowPlayingItem {
            currentKey = "\(item.title ?? "")|\(item.artist ?? "")|\(Int(item.playbackDuration.rounded()))"
        } else {
            currentKey = ""
        }
        if currentKey != lastTrackKey {
            refreshFromAppleMusic()
            return
        }

        let currentPos = player.currentPlaybackTime
        if currentPos.isFinite && currentPos >= 0 {
            position = currentPos
        }
        let playingNow = player.playbackState == .playing
        if playingNow != isPlaying {
            isPlaying = playingNow
            publishWidgetSnapshot()
        } else if playingNow, hasTrack, lastPublishedAt != .distantPast {
            let expected = lastPublishedPos + Date().timeIntervalSince(lastPublishedAt)
            if abs(position - expected) > 0.5 {
                publishWidgetSnapshot()
            } else {
                syncLiveActivity(force: false)
            }
        }
    }

    private func applySpotifyState(_ state: SpotifyPlayerSnapshot) {
        guard !isDemoMode else { return }
        let wasPlaying = isPlaying
        activeSource = .spotify
        let key = "spotify|\(state.trackURI)"

        title = state.title
        artist = state.artist
        album = state.album
        duration = state.duration
        spotifyAnchorPos = state.position
        spotifyAnchorTime = state.capturedAt
        position = state.position
        isPlaying = state.isPlaying
        lastSpotifyURI = state.trackURI

        if key != lastTrackKey {
            lastTrackKey = key
            artwork = nil
            accent = Self.fallbackColor(for: key)
            lines = []
            isLoadingLyrics = true
            publishWidgetSnapshot()

            lyricsTask?.cancel()
            lyricsTask = Task { [weak self] in
                let found = await IOSLyricsService.fetchLyrics(
                    title: state.title,
                    artist: state.artist,
                    duration: state.duration
                )
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard self?.lastTrackKey == key else { return }
                    self?.lines = found
                    self?.isLoadingLyrics = false
                    self?.publishWidgetSnapshot()
                }
            }
        } else {
            let expected = lastPublishedPos + state.capturedAt.timeIntervalSince(lastPublishedAt)
            if state.isPlaying != wasPlaying || abs(state.position - expected) > 0.6 {
                publishWidgetSnapshot()
            }
        }
    }

    private func refreshFromAppleMusic() {
        guard !isDemoMode, activeSource != .spotify else { return }
        guard let item = player.nowPlayingItem else {
            if hasTrack {
                title = ""
                artist = ""
                album = ""
                duration = 0
                position = 0
                isPlaying = false
                lines = []
                artwork = nil
                accent = .fallback
                lastTrackKey = ""
                publishWidgetSnapshot()
            }
            return
        }

        let newTitle = item.title ?? ""
        let newArtist = item.artist ?? ""
        let newAlbum = item.albumTitle ?? ""
        let newDuration = item.playbackDuration
        let key = "\(newTitle)|\(newArtist)|\(Int(newDuration.rounded()))"

        title = newTitle
        artist = newArtist
        album = newAlbum
        duration = newDuration
        let currentPos = player.currentPlaybackTime
        position = (currentPos.isFinite && currentPos >= 0) ? currentPos : 0
        isPlaying = player.playbackState == .playing

        if key != lastTrackKey {
            lastTrackKey = key
            artwork = item.artwork?.image(at: CGSize(width: 240, height: 240))
            accent = Self.extractAccent(from: artwork) ?? Self.fallbackColor(for: key)
            lines = []
            isLoadingLyrics = true
            publishWidgetSnapshot()

            lyricsTask?.cancel()
            lyricsTask = Task { [weak self] in
                let found = await IOSLyricsService.fetchLyrics(title: newTitle, artist: newArtist, duration: newDuration)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard self?.lastTrackKey == key else { return }
                    self?.lines = found
                    self?.isLoadingLyrics = false
                    self?.publishWidgetSnapshot()
                }
            }
        } else {
            publishWidgetSnapshot()
        }
    }

    private func publishWidgetSnapshot() {
        guard hasTrack else {
            lastPublishedAt = .distantPast
            WidgetSnapshotStore.save(.empty)
            WidgetSnapshotStore.saveLiveActivityArtwork(nil)
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshotStore.iosWidgetKind)
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshotStore.vinylWidgetKind)
            endLiveActivity()
            return
        }
        let jpeg = artwork.flatMap { img -> Data? in
            let renderer = UIGraphicsImageRenderer(size: CGSize(width: 160, height: 160))
            let resized = renderer.image { _ in img.draw(in: CGRect(x: 0, y: 0, width: 160, height: 160)) }
            return resized.jpegData(compressionQuality: 0.72)
        }
        WidgetSnapshotStore.saveLiveActivityArtwork(jpeg)
        // Sample a fresh playback time right alongside `capturedAt` so async lyrics loads
        // or image encoding never make the widgets lag behind the song.
        let capturedAt = Date()
        if activeSource == .spotify {
            if isPlaying {
                let elapsed = capturedAt.timeIntervalSince(spotifyAnchorTime)
                position = min(max(0, spotifyAnchorPos + elapsed), max(duration, 1))
            }
        } else if activeSource == .appleMusic {
            let fresh = player.currentPlaybackTime
            if fresh.isFinite && fresh >= 0 {
                position = fresh
            }
            isPlaying = player.playbackState == .playing
        }
        lastPublishedPos = position
        lastPublishedAt = capturedAt
        let snapshot = WidgetSnapshot(
            trackTitle: title,
            artist: artist,
            album: album,
            isPlaying: isPlaying,
            position: position,
            duration: duration,
            capturedAt: capturedAt,
            offset: 0,
            lines: lines,
            accent: accent,
            artworkJPEG: jpeg
        )
        WidgetSnapshotStore.save(snapshot)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshotStore.iosWidgetKind)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshotStore.vinylWidgetKind)
        syncLiveActivity(force: true)
    }

    // MARK: - Live Activity (Lock Screen and Dynamic Island)

    private func syncLiveActivity(force: Bool) {
        guard hasTrack else {
            endLiveActivity()
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        let leadIn = 0.28
        let activeIdx = activeLineIndex(leadIn: leadIn)
        let currentText: String
        let nextText: String?
        if let idx = activeIdx, idx < lines.count {
            currentText = lines[idx].text
            nextText = (idx + 1 < lines.count) ? lines[idx + 1].text : nil
        } else {
            currentText = title
            nextText = lines.first?.text ?? (artist.isEmpty ? nil : artist)
        }

        let artKey = artwork != nil ? lastTrackKey : ""
        let key = "\(title)|\(currentText)|\(nextText ?? "")|\(isPlaying)|\(activeSource.rawValue)|\(artKey)|\(liveSpinStep)"
        guard force || key != lastActivityKey else { return }
        lastActivityKey = key

        let prog = duration > 0 ? min(max(position / duration, 0), 1) : 0
        let state = LyricsActivityAttributes.ContentState(
            trackTitle: title,
            artist: artist,
            currentLine: currentText,
            nextLine: nextText,
            isPlaying: isPlaying,
            progress: prog,
            accent: accent,
            sourceName: activeSource.rawValue,
            artworkKey: artKey,
            vinylDegrees: Double(liveSpinStep) * 36.0,
            spinDuration: isPlaying ? 1.0 : 0
        )
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(30))

        Task { @MainActor in
            if let existing = Activity<LyricsActivityAttributes>.activities.first {
                await existing.update(content)
            } else {
                let attributes = LyricsActivityAttributes(sessionID: UUID().uuidString)
                _ = try? Activity<LyricsActivityAttributes>.request(
                    attributes: attributes,
                    content: content,
                    pushType: nil
                )
            }
        }

        ensureLiveActivityLoop()
    }

    /// Strict 1.0 s periodic loop while playing so the Lock Screen & Dynamic Island vinyl
    /// spins at a 100% constant 36°/sec completely independent of lyric changes.
    private func ensureLiveActivityLoop() {
        guard hasTrack, isPlaying else {
            liveActivityTimerTask?.cancel()
            liveActivityTimerTask = nil
            return
        }
        guard liveActivityTimerTask == nil else { return }

        liveActivityTimerTask = Task { @MainActor [weak self] in
            let clock = ContinuousClock()
            var nextTick = clock.now.advanced(by: .seconds(1))
            while !Task.isCancelled {
                try? await clock.sleep(until: nextTick, tolerance: .milliseconds(20))
                nextTick = nextTick.advanced(by: .seconds(1))
                guard !Task.isCancelled, let self, self.hasTrack, self.isPlaying else { break }
                if self.activeSource == .spotify {
                    self.position = min(max(0, self.spotifyAnchorPos + Date().timeIntervalSince(self.spotifyAnchorTime)), max(self.duration, 1))
                } else if self.isDemoMode {
                    self.position = min(max(0, self.demoAnchorPos + Date().timeIntervalSince(self.demoAnchorTime)), max(self.duration, 1))
                } else {
                    let fresh = self.player.currentPlaybackTime
                    if fresh.isFinite && fresh >= 0 { self.position = fresh }
                }
                self.liveSpinStep += 1
                self.syncLiveActivity(force: true)
            }
            self?.liveActivityTimerTask = nil
        }
    }

    private func endLiveActivity() {
        liveActivityTimerTask?.cancel()
        liveActivityTimerTask = nil
        liveSpinStep = 0
        lastActivityKey = ""
        Task { @MainActor in
            for activity in Activity<LyricsActivityAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    private static func extractAccent(from image: UIImage?) -> WidgetRGB? {
        guard let cg = image?.cgImage else { return nil }
        let side = 8
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let ctx = CGContext(
            data: &pixels, width: side, height: side, bitsPerComponent: 8,
            bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        var rSum = 0.0, gSum = 0.0, bSum = 0.0, count = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            rSum += Double(pixels[i]) / 255
            gSum += Double(pixels[i + 1]) / 255
            bSum += Double(pixels[i + 2]) / 255
            count += 1
        }
        guard count > 0 else { return nil }
        return WidgetRGB(r: rSum / count, g: gSum / count, b: bSum / count)
    }

    private static func fallbackColor(for seed: String) -> WidgetRGB {
        let hash = seed.utf8.reduce(5381) { (($0 << 5) &+ $0) &+ Int($1) }
        let hue = Double(abs(hash) % 360) / 360.0
        let uiColor = UIColor(hue: hue, saturation: 0.55, brightness: 0.65, alpha: 1)
        var r: CGFloat = 0.2, g: CGFloat = 0.2, b: CGFloat = 0.3, a: CGFloat = 1
        uiColor.getRed(&r, green: &g, blue: &b, alpha: &a)
        return WidgetRGB(r: r, g: g, b: b)
    }
}
