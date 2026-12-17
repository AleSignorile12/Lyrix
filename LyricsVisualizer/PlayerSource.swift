import AppKit
import os

/// Spike logs. Read them with:
/// `log stream --level debug --predicate 'subsystem == "com.alessandrosignorile.LyricsVisualizer"'`
nonisolated let spikeLog = Logger(subsystem: "com.alessandrosignorile.LyricsVisualizer", category: "spike")

// MARK: - Models

nonisolated enum PlayerKind: String, CaseIterable, Identifiable, Sendable {
    case spotify = "Spotify"
    case music = "Music"
    case demo = "Demo"  // the built-in pretend player (DemoSource)

    var id: Self { self }

    /// The music apps we script; Demo mode replaces them while it's on.
    static let realPlayers: [PlayerKind] = [.spotify, .music]

    var bundleID: String {
        switch self {
        case .spotify: "com.spotify.client"
        case .music: "com.apple.Music"
        case .demo: ""
        }
    }

    var isRunning: Bool {
        !bundleID.isEmpty && !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }
}

nonisolated enum PlaybackState: String, Sendable {
    case playing, paused, stopped, unknown

    /// Both players use the same four-character codes for their `player state` enum.
    init(code: UInt32) {
        switch code {
        case 0x6B50_5350: self = .playing  // 'kPSP'
        case 0x6B50_5370: self = .paused   // 'kPSp'
        case 0x6B50_5353: self = .stopped  // 'kPSS'
        default: self = .unknown           // Music also has fast forwarding / rewinding
        }
    }
}

nonisolated struct TrackInfo: Equatable, Sendable {
    var id: String
    var title: String
    var artist: String
    var album: String
    /// Always seconds, after any unit fix.
    var duration: Double
    /// Exactly what the player returned, to check the unit.
    var rawDuration: Double
}

/// One reading of the real player position.
nonisolated struct PositionSample: Sendable {
    var state: PlaybackState
    var position: Double
    var trackID: String?
    /// Our best guess of the moment the player measured `position`:
    /// halfway through the Apple event round trip.
    var sampledAt: ContinuousClock.Instant
    /// Round trip of the `player position` event alone.
    var positionLatency: Duration
    /// Round trip of the whole reading (state + track ID + position).
    var totalLatency: Duration
}

nonisolated enum PermissionStatus: Equatable, Sendable {
    case granted, notAsked, denied, notRunning
    case other(Int32)

    init(_ status: OSStatus) {
        switch status {
        case noErr: self = .granted
        case -1744: self = .notAsked    // errAEEventWouldRequireUserConsent
        case -1743: self = .denied      // errAEEventNotPermitted
        case -600: self = .notRunning   // procNotFound
        default: self = .other(status)
        }
    }
}

nonisolated enum PlayerError: Error, Equatable {
    case notRunning, permissionDenied, needsPermission, timedOut, noValue
    case appleEvent(Int)

    init(_ error: NSError) {
        switch error.code {
        case -1743: self = .permissionDenied
        case -1744: self = .needsPermission
        case -1712: self = .timedOut
        case -600, -609: self = .notRunning
        default: self = .appleEvent(error.code)
        }
    }

    var message: String {
        switch self {
        case .notRunning: "The player isn't running."
        case .permissionDenied: "Access was denied (error -1743). Turn it on in System Settings → Privacy & Security → Automation → LyricsVisualizer."
        case .needsPermission: "LyricsVisualizer needs permission to read the player (error -1744)."
        case .timedOut: "The player didn't answer in time (error -1712)."
        case .noValue: "The player returned nothing (no track?)."
        case .appleEvent(let code): "Apple event failed with error \(code)."
        }
    }
}

// MARK: - Protocol

/// A music app we can read. Each implementation is an actor on its own serial queue,
/// so a slow or frozen player blocks that queue, never the main thread.
protocol PlayerSource: Actor {
    nonisolated var kind: PlayerKind { get }
    /// Checks the Automation permission. With `ask: true` macOS shows the prompt
    /// (only the first time) and this call waits until the user answers.
    func permission(ask: Bool) -> PermissionStatus
    func readPosition() throws(PlayerError) -> PositionSample
    func readTrack() throws(PlayerError) -> TrackInfo
    func playPause() throws(PlayerError)
    func nextTrack() throws(PlayerError)
    func previousTrack() throws(PlayerError)
    func seek(to seconds: Double) throws(PlayerError)
    func readVolume() -> Int?
    func setVolume(_ volume: Int) throws(PlayerError)
    /// The current track's artwork, or where to download it.
    func readArtwork() -> ArtworkSource?
}

nonisolated extension Duration {
    var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) * 1e-18
    }
    var milliseconds: Double { seconds * 1000 }
}
