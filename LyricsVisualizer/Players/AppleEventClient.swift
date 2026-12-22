import AppKit
import ScriptingBridge

/// Sends Apple events to one player through ScriptingBridge.
///
/// Not thread-safe: each player actor owns one and uses it only on its own queue.
nonisolated final class AppleEventClient: NSObject, SBApplicationDelegate {
    let bundleID: String
    private var app: SBApplication?
    private var appPID: pid_t = 0
    private var lastError: NSError?

    init(bundleID: String) {
        self.bundleID = bundleID
    }

    /// See `PlayerSource.permission(ask:)`. Blocks while the prompt is on screen.
    func permissionStatus(ask: Bool) -> OSStatus { Self.permissionStatus(bundleID, ask: ask) }

    /// Never shows the prompt. Nil if macOS didn't answer within 2 s: ask again later.
    nonisolated static func quickPermission(_ bundleID: String) async -> PermissionStatus? {
        await withTimeLimit(.seconds(2)) { PermissionStatus(permissionStatus(bundleID, ask: false)) }
    }

    nonisolated private static func permissionStatus(_ bundleID: String, ask: Bool) -> OSStatus {
        // By process, not by bundle ID: on macOS 27 the bundle ID version hung every time
        // while Spotify was running, the process one answered in 60 ms (14 Dec).
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
            return OSStatus(procNotFound)
        }
        let target = NSAppleEventDescriptor(processIdentifier: app.processIdentifier)
        // Ask about the exact event we send most: "get data" ('core'/'getd').
        return AEDeterminePermissionToAutomateTarget(
            target.aeDesc, AEEventClass(kAECoreSuite), AEEventID(kAEGetData), ask)
    }

    /// Reads one property of the app, or of its current track.
    /// Every call is one Apple event round trip.
    func value(_ key: String, ofTrack: Bool = false) throws(PlayerError) -> Any {
        let app = try connectedApp()
        lastError = nil
        // `currentTrack` is only a reference: getting it sends no event.
        let target: NSObject = ofTrack ? (app.value(forKey: "currentTrack") as? NSObject ?? app) : app
        let result = target.value(forKey: key)
        if let lastError { throw PlayerError(lastError) }
        guard let result else { throw .noValue }
        return result
    }

    func double(_ key: String, ofTrack: Bool = false) throws(PlayerError) -> Double {
        guard let number = try value(key, ofTrack: ofTrack) as? NSNumber else { throw .noValue }
        return number.doubleValue
    }

    func string(_ key: String, ofTrack: Bool = false) throws(PlayerError) -> String {
        guard let text = try value(key, ofTrack: ofTrack) as? String else { throw .noValue }
        return text
    }

    /// The first artwork of the current track (Music), or nil. Two events: count, then data.
    func artworkData() -> Data? {
        guard let app = try? connectedApp(),
              let track = app.value(forKey: "currentTrack") as? NSObject,
              let artworks = track.value(forKey: "artworks") as? SBElementArray else { return nil }
        lastError = nil
        guard artworks.count > 0, lastError == nil, let artwork = artworks.object(at: 0) as? NSObject else { return nil }
        if let data = artwork.value(forKey: "rawData") as? Data, lastError == nil { return data }
        lastError = nil
        return (artwork.value(forKey: "data") as? NSImage)?.tiffRepresentation
    }

    /// Sends a command with no arguments, such as `playpause`.
    func command(_ name: String) throws(PlayerError) {
        let app = try connectedApp()
        lastError = nil
        app.perform(NSSelectorFromString(name))
        if let lastError { throw PlayerError(lastError) }
    }

    /// Writes one property of the app, such as `playerPosition` (seeking).
    func set(_ key: String, to newValue: Any) throws(PlayerError) {
        let app = try connectedApp()
        lastError = nil
        app.setValue(newValue, forKey: key)
        if let lastError { throw PlayerError(lastError) }
    }

    /// Reads state, track ID and position, timing the position call on its own.
    func readPosition(trackIDKey: String) throws(PlayerError) -> PositionSample {
        let clock = ContinuousClock()
        let start = clock.now
        let stateCode = (try value("playerState") as? NSNumber)?.uint32Value ?? 0
        let trackID = try? string(trackIDKey, ofTrack: true)
        let before = clock.now
        let position = try double("playerPosition")
        let after = clock.now
        return PositionSample(
            state: PlaybackState(code: stateCode),
            position: position,
            trackID: trackID,
            sampledAt: before + (after - before) / 2,
            positionLatency: after - before,
            totalLatency: after - start)
    }

    /// Targets the player by process ID, so an event can never launch a player
    /// that isn't running (risk A3). Reconnects if the player was restarted.
    private func connectedApp() throws(PlayerError) -> SBApplication {
        guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
            app = nil
            throw .notRunning
        }
        if let app, appPID == running.processIdentifier { return app }
        guard let newApp = SBApplication(processIdentifier: running.processIdentifier) else { throw .notRunning }
        newApp.delegate = self
        newApp.timeout = 120  // ticks (1/60 s) = 2 s, so a frozen player can't hang us (risk A9)
        app = newApp
        appPID = running.processIdentifier
        return newApp
    }

    // SBApplicationDelegate: called on the same thread, during the failing call.
    func eventDidFail(_ event: UnsafePointer<AppleEvent>, withError error: any Error) -> Any? {
        lastError = error as NSError
        return nil
    }
}
