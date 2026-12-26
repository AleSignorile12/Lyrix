import Foundation
import SpotifyiOS
import UIKit

nonisolated struct SpotifyPlayerSnapshot: Sendable {
    let trackURI: String
    let title: String
    let artist: String
    let album: String
    let duration: Double
    let position: Double
    let isPlaying: Bool
    let capturedAt: Date
}

/// The local connection to the Spotify app (App Remote, no server).
///
/// Spotify only answers while it's awake, so a failed connection says nothing about the login:
/// the login is kept, and the Spotify app is opened only from a tap on Connect, once per tap.
@MainActor
final class SpotifyRemoteManager: NSObject {
    enum State: Equatable {
        /// Not connected, and nothing under way.
        case idle
        case connecting
        /// The Spotify app is open for the person to say yes.
        case authorizing
        case connected
        case failed(String)
    }

    static let clientID = "ab8fb6309e1843a58cb1d2b29296dfea"
    static let redirectURL = URL(string: "lyricsvisualizer://spotify-callback")!

    private static let tokenDefaultsKey = "spotifyAppRemoteAccessToken"
    private static let attemptsPerConnect = 3
    /// The SDK sometimes never answers: give up on an attempt after this.
    private static let attemptTimeout: Duration = .seconds(4)

    var onStateChanged: ((State) -> Void)?
    var onPlayerState: ((SpotifyPlayerSnapshot) -> Void)?
    var onArtwork: ((String, UIImage) -> Void)?

    private(set) var state: State = .idle {
        didSet { if state != oldValue { onStateChanged?(state) } }
    }
    /// The first player state after connecting has arrived, so commands act on what's playing.
    private(set) var isReady = false

    private lazy var appRemote: SPTAppRemote = {
        let configuration = SPTConfiguration(clientID: Self.clientID, redirectURL: Self.redirectURL)
        let remote = SPTAppRemote(configuration: configuration, logLevel: .error)
        remote.delegate = self
        if let savedToken = UserDefaults.standard.string(forKey: Self.tokenDefaultsKey), !savedToken.isEmpty {
            remote.connectionParameters.accessToken = savedToken
        }
        return remote
    }()

    private var artworkURI = ""
    private var isPaused = true
    /// The connection under way was asked for with a tap: it may open Spotify if it has to.
    private var mayOpenSpotify = false
    private var attemptsLeft = 0
    private var attemptTask: Task<Void, Never>?

    var hasLogin: Bool { !(appRemote.connectionParameters.accessToken ?? "").isEmpty }
    var isConnected: Bool { state == .connected }

    // MARK: - Connecting

    /// Connects without ever leaving the app. Does nothing without a login.
    func connectQuietly() {
        guard hasLogin, state != .connected, state != .connecting else { return }
        beginConnecting()
    }

    /// From a tap: tries quietly first, and opens Spotify only when that's the only way.
    func connectFromTap() {
        guard state != .connected else { return refreshPlayerState() }
        mayOpenSpotify = true
        if hasLogin {
            if state != .connecting { beginConnecting() }
        } else {
            openSpotifyToAuthorize()
        }
    }

    func disconnect() {
        attemptTask?.cancel()
        attemptsLeft = 0
        mayOpenSpotify = false
        isReady = false
        state = .idle
        if appRemote.isConnected { appRemote.disconnect() }
    }

    /// Back in the app without an answer from Spotify (the person came back on their own).
    func checkAuthorizationReturned() {
        guard state == .authorizing else { return }
        attemptTask?.cancel()
        attemptTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self, self.state == .authorizing else { return }
            self.state = .failed("Spotify didn't confirm. Tap to try again.")
        }
    }

    /// Waits for a connection that knows what's playing.
    func waitUntilReady(timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if isConnected, isReady { return true }
            switch state {
            case .failed, .idle: return false
            default: break
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return isConnected && isReady
    }

    /// Handles the `lyricsvisualizer://spotify-callback` redirect from the Spotify app.
    /// Other links (the widgets') only open the app.
    func handleOpenURL(_ url: URL) {
        guard url.scheme?.lowercased() == Self.redirectURL.scheme, url.host() == Self.redirectURL.host() else { return }
        let params = appRemote.authorizationParameters(from: url)
        if let token = params?[SPTAppRemoteAccessTokenKey], !token.isEmpty {
            appRemote.connectionParameters.accessToken = token
            UserDefaults.standard.set(token, forKey: Self.tokenDefaultsKey)
            mayOpenSpotify = false
            beginConnecting()
        } else {
            state = .failed(params?[SPTAppRemoteErrorDescriptionKey] ?? "Spotify didn't confirm. Tap to try again.")
        }
    }

    private func beginConnecting() {
        attemptsLeft = Self.attemptsPerConnect
        state = .connecting
        attempt()
    }

    private func attempt() {
        attemptsLeft -= 1
        attemptTask?.cancel()
        appRemote.connect()
        attemptTask = Task { [weak self] in
            try? await Task.sleep(for: Self.attemptTimeout)
            guard !Task.isCancelled else { return }
            self?.attemptFailed()
        }
    }

    private func attemptFailed() {
        guard state == .connecting else { return }
        attemptTask?.cancel()
        guard attemptsLeft <= 0 else {
            attemptTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled, let self, self.state == .connecting else { return }
                self.attempt()
            }
            return
        }
        if mayOpenSpotify {
            openSpotifyToAuthorize()
        } else {
            state = .failed("Spotify is asleep. Press play in Spotify, or tap Connect.")
        }
    }

    private func openSpotifyToAuthorize() {
        mayOpenSpotify = false  // once per tap
        state = .authorizing
        appRemote.authorizeAndPlayURI("") { [weak self] launched in
            Task { @MainActor [weak self] in
                guard let self, !launched else { return }
                self.state = .failed("Install the Spotify app on this iPhone to connect.")
            }
        }
    }

    // MARK: - Controls

    func togglePlayPause() {
        guard isConnected else { return }
        if isPaused { appRemote.playerAPI?.resume(nil) } else { appRemote.playerAPI?.pause(nil) }
        isPaused.toggle()
    }

    func nextTrack() {
        guard isConnected else { return }
        appRemote.playerAPI?.skip(toNext: nil)
    }

    func previousTrack() {
        guard isConnected else { return }
        appRemote.playerAPI?.skip(toPrevious: nil)
    }

    func seek(to seconds: Double) {
        guard isConnected else { return }
        appRemote.playerAPI?.seek(toPosition: Int(max(0, seconds) * 1000), callback: nil)
    }

    /// Asks Spotify what's playing, in case its own updates miss a track change.
    func refreshPlayerState() {
        guard isConnected else { return }
        appRemote.playerAPI?.getPlayerState { [weak self] result, _ in
            guard let state = result as? any SPTAppRemotePlayerState else { return }
            let snapshot = Self.makeSnapshot(from: state)
            Task { @MainActor [weak self] in self?.handle(snapshot) }
        }
    }

    // MARK: - Player state

    private func handle(_ snapshot: SpotifyPlayerSnapshot) {
        guard isConnected else { return }
        isPaused = !snapshot.isPlaying
        isReady = true
        onPlayerState?(snapshot)
    }

    /// Fetches the cover of the song playing. Answers through `onArtwork`; if it fails the next
    /// call tries again.
    func fetchArtwork(for uri: String) {
        guard isConnected, artworkURI != uri else { return }
        artworkURI = uri
        let imageAPI = appRemote.imageAPI
        appRemote.playerAPI?.getPlayerState { [weak self] result, _ in
            guard let state = result as? any SPTAppRemotePlayerState, state.track.uri == uri, let imageAPI else {
                Task { @MainActor [weak self] in self?.artworkFailed(uri) }
                return
            }
            imageAPI.fetchImage(forItem: state.track, with: CGSize(width: 300, height: 300)) { [weak self] result, _ in
                let data = (result as? UIImage)?.jpegData(compressionQuality: 0.9)
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    guard let data, let image = UIImage(data: data) else { return self.artworkFailed(uri) }
                    if self.artworkURI == uri { self.artworkURI = "" }
                    self.onArtwork?(uri, image)
                }
            }
        }
    }

    private func artworkFailed(_ uri: String) {
        if artworkURI == uri { artworkURI = "" }
    }

    nonisolated private static func makeSnapshot(from state: any SPTAppRemotePlayerState) -> SpotifyPlayerSnapshot {
        let track = state.track
        return SpotifyPlayerSnapshot(
            trackURI: track.uri,
            title: track.name,
            artist: track.artist.name,
            album: track.album.name,
            duration: Double(track.duration) / 1000.0,
            position: Double(state.playbackPosition) / 1000.0,
            isPlaying: !state.isPaused,
            capturedAt: Date()
        )
    }
}

extension SpotifyRemoteManager: SPTAppRemoteDelegate {
    nonisolated func appRemoteDidEstablishConnection(_ appRemote: SPTAppRemote) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            // Asked to disconnect in the meantime.
            guard self.state != .idle else { return self.appRemote.disconnect() }
            self.attemptTask?.cancel()
            self.mayOpenSpotify = false
            self.artworkURI = ""
            self.isReady = false
            self.state = .connected
            self.appRemote.playerAPI?.delegate = self
            self.appRemote.playerAPI?.subscribe(toPlayerState: { _, _ in })
            self.refreshPlayerState()
        }
    }

    nonisolated func appRemote(_ appRemote: SPTAppRemote, didFailConnectionAttemptWithError error: (any Error)?) {
        Task { @MainActor [weak self] in self?.attemptFailed() }
    }

    nonisolated func appRemote(_ appRemote: SPTAppRemote, didDisconnectWithError error: (any Error)?) {
        Task { @MainActor [weak self] in
            // Dropped by Spotify, not by us: try to get it back quietly.
            guard let self, self.state == .connected else { return }
            self.isReady = false
            self.beginConnecting()
        }
    }
}

extension SpotifyRemoteManager: SPTAppRemotePlayerStateDelegate {
    nonisolated func playerStateDidChange(_ playerState: any SPTAppRemotePlayerState) {
        let snapshot = Self.makeSnapshot(from: playerState)
        Task { @MainActor [weak self] in self?.handle(snapshot) }
    }
}
