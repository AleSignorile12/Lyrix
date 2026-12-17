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

/// Manages the local Spotify iOS App Remote connection (no backend server required).
@MainActor
final class SpotifyRemoteManager: NSObject {
    static let clientID = "ab8fb6309e1843a58cb1d2b29296dfea"
    static let redirectURL = URL(string: "lyricsvisualizer://spotify-callback")!

    private static let tokenDefaultsKey = "spotifyAppRemoteAccessToken"

    var onConnectionChanged: ((Bool, String?) -> Void)?
    var onPlayerState: ((SpotifyPlayerSnapshot) -> Void)?
    var onArtwork: ((String, UIImage) -> Void)?

    private(set) var isConnected = false
    private(set) var lastStatusMessage: String?

    private lazy var configuration: SPTConfiguration = {
        SPTConfiguration(clientID: Self.clientID, redirectURL: Self.redirectURL)
    }()

    private lazy var appRemote: SPTAppRemote = {
        let remote = SPTAppRemote(configuration: configuration, logLevel: .error)
        remote.delegate = self
        if let savedToken = UserDefaults.standard.string(forKey: Self.tokenDefaultsKey), !savedToken.isEmpty {
            remote.connectionParameters.accessToken = savedToken
        }
        return remote
    }()

    private var lastArtworkURI = ""
    private var lastIsPaused = true
    private var wantsConnection = false
    private var isBackgroundDisconnect = false

    func connectOrAuthorize() {
        wantsConnection = true
        lastStatusMessage = "Connecting to Spotify…"
        onConnectionChanged?(false, lastStatusMessage)

        if let token = appRemote.connectionParameters.accessToken, !token.isEmpty {
            appRemote.connect()
        } else {
            authorizeInSpotifyApp()
        }
    }

    func disconnect() {
        wantsConnection = false
        if appRemote.isConnected {
            appRemote.disconnect()
        }
        isConnected = false
        lastStatusMessage = nil
        onConnectionChanged?(false, nil)
    }

    func reconnectIfNeeded() {
        isBackgroundDisconnect = false
        guard wantsConnection, !appRemote.isConnected,
              let token = appRemote.connectionParameters.accessToken, !token.isEmpty else { return }
        appRemote.connect()
    }

    func disconnectForBackground() {
        if appRemote.isConnected {
            isBackgroundDisconnect = true
            appRemote.disconnect()
        }
    }

    /// Handles the `lyricsvisualizer://spotify-callback` redirect from the Spotify app.
    @discardableResult
    func handleOpenURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == Self.redirectURL.scheme?.lowercased() else { return false }
        let params = appRemote.authorizationParameters(from: url)

        if let token = params?[SPTAppRemoteAccessTokenKey], !token.isEmpty {
            appRemote.connectionParameters.accessToken = token
            UserDefaults.standard.set(token, forKey: Self.tokenDefaultsKey)
            wantsConnection = true
            appRemote.connect()
            return true
        }

        if let errorDesc = params?[SPTAppRemoteErrorDescriptionKey], !errorDesc.isEmpty {
            lastStatusMessage = "Spotify auth error: \(errorDesc)"
            onConnectionChanged?(false, lastStatusMessage)
            return true
        }
        return false
    }

    func togglePlayPause() {
        guard appRemote.isConnected else { return }
        if lastIsPaused {
            appRemote.playerAPI?.resume(nil)
        } else {
            appRemote.playerAPI?.pause(nil)
        }
    }

    func nextTrack() {
        guard appRemote.isConnected else { return }
        appRemote.playerAPI?.skip(toNext: nil)
    }

    func previousTrack() {
        guard appRemote.isConnected else { return }
        appRemote.playerAPI?.skip(toPrevious: nil)
    }

    func seek(to seconds: Double) {
        guard appRemote.isConnected else { return }
        let ms = Int(max(0, seconds) * 1000.0)
        appRemote.playerAPI?.seek(toPosition: ms, callback: nil)
    }

    /// Lightweight poll fallback in case Spotify's push subscription misses a natural track change.
    func refreshPlayerState() {
        guard appRemote.isConnected else { return }
        appRemote.playerAPI?.getPlayerState { [weak self] result, _ in
            guard let state = result as? any SPTAppRemotePlayerState else { return }
            let snapshot = Self.makeSnapshot(from: state)
            Task { @MainActor [weak self] in
                self?.handleSnapshot(snapshot)
            }
        }
    }

    private func authorizeInSpotifyApp() {
        appRemote.authorizeAndPlayURI("") { [weak self] launched in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if !launched {
                    self.wantsConnection = false
                    self.lastStatusMessage = "Install the Spotify app on this iPhone to connect."
                    self.onConnectionChanged?(false, self.lastStatusMessage)
                }
            }
        }
    }

    private func handleSnapshot(_ snapshot: SpotifyPlayerSnapshot) {
        lastIsPaused = !snapshot.isPlaying
        onPlayerState?(snapshot)

        if snapshot.trackURI != lastArtworkURI {
            lastArtworkURI = snapshot.trackURI
            let uri = snapshot.trackURI
            let imageAPI = appRemote.imageAPI
            appRemote.playerAPI?.getPlayerState { [weak self] result, _ in
                guard let state = result as? any SPTAppRemotePlayerState else { return }
                imageAPI?.fetchImage(forItem: state.track, with: CGSize(width: 240, height: 240)) { [weak self] imgResult, _ in
                    guard let image = imgResult as? UIImage,
                          let data = image.jpegData(compressionQuality: 0.88) else { return }
                    Task { @MainActor [weak self] in
                        guard let decoded = UIImage(data: data) else { return }
                        self?.onArtwork?(uri, decoded)
                    }
                }
            }
        }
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
            self.isConnected = true
            self.lastStatusMessage = nil
            self.onConnectionChanged?(true, nil)

            self.appRemote.playerAPI?.delegate = self
            self.appRemote.playerAPI?.subscribe(toPlayerState: { _, _ in })
            self.appRemote.playerAPI?.getPlayerState { [weak self] result, _ in
                guard let state = result as? any SPTAppRemotePlayerState else { return }
                let snapshot = Self.makeSnapshot(from: state)
                Task { @MainActor [weak self] in
                    self?.handleSnapshot(snapshot)
                }
            }
        }
    }

    nonisolated func appRemote(_ appRemote: SPTAppRemote, didFailConnectionAttemptWithError error: (any Error)?) {
        let message = error?.localizedDescription
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isConnected = false
            // Stored token likely expired or Spotify isn't awake: re-authorize via Spotify app once.
            if self.wantsConnection, self.appRemote.connectionParameters.accessToken != nil {
                self.appRemote.connectionParameters.accessToken = nil
                UserDefaults.standard.removeObject(forKey: Self.tokenDefaultsKey)
                self.authorizeInSpotifyApp()
            } else {
                self.lastStatusMessage = message ?? "Could not connect to Spotify."
                self.onConnectionChanged?(false, self.lastStatusMessage)
            }
        }
    }

    nonisolated func appRemote(_ appRemote: SPTAppRemote, didDisconnectWithError error: (any Error)?) {
        let message = error?.localizedDescription
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isConnected = false
            let silent = self.isBackgroundDisconnect
            self.isBackgroundDisconnect = false
            self.onConnectionChanged?(false, silent ? nil : message)
        }
    }
}

extension SpotifyRemoteManager: SPTAppRemotePlayerStateDelegate {
    nonisolated func playerStateDidChange(_ playerState: any SPTAppRemotePlayerState) {
        let snapshot = Self.makeSnapshot(from: playerState)
        Task { @MainActor [weak self] in
            self?.handleSnapshot(snapshot)
        }
    }
}
