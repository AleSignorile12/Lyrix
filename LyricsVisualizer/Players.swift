import Foundation

actor SpotifySource: PlayerSource {
    nonisolated let kind = PlayerKind.spotify
    // Run this actor on its own serial queue: Apple events block until the reply arrives.
    private let queue = DispatchSerialQueue(label: "LyricsVisualizer.spotify")
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }
    private let client = AppleEventClient(bundleID: PlayerKind.spotify.bundleID)

    func permission(ask: Bool) -> PermissionStatus {
        PermissionStatus(client.permissionStatus(ask: ask))
    }

    func readPosition() throws(PlayerError) -> PositionSample {
        try client.readPosition(trackIDKey: "id")  // "spotify:track:…"
    }

    func readTrack() throws(PlayerError) -> TrackInfo {
        let raw = try client.double("duration", ofTrack: true)
        return TrackInfo(
            id: try client.string("id", ofTrack: true),
            title: try client.string("name", ofTrack: true),
            artist: try client.string("artist", ofTrack: true),
            album: try client.string("album", ofTrack: true),
            // The dictionary says seconds, but this is milliseconds (measured in the spike).
            duration: raw / 1000,
            rawDuration: raw)
    }

    func playPause() throws(PlayerError) {
        try client.command("playpause")
    }

    func nextTrack() throws(PlayerError) {
        try client.command("nextTrack")
    }

    func previousTrack() throws(PlayerError) {
        try client.command("previousTrack")
    }

    func seek(to seconds: Double) throws(PlayerError) {
        try client.set("playerPosition", to: seconds)
    }

    func readVolume() -> Int? {
        guard let v = try? client.double("soundVolume") else { return nil }
        return min(max(Int(v.rounded()), 0), 100)
    }

    func setVolume(_ volume: Int) throws(PlayerError) {
        try client.set("soundVolume", to: min(max(volume, 0), 100))
    }

    /// Spotify only gives a link to the artwork on its image server; the model downloads it.
    func readArtwork() -> ArtworkSource? {
        guard let link = try? client.string("artworkUrl", ofTrack: true),
              let url = URL(string: link), ArtworkLoader.isAllowed(url) else { return nil }
        return .url(url)
    }
}

actor MusicSource: PlayerSource {
    nonisolated let kind = PlayerKind.music
    private let queue = DispatchSerialQueue(label: "LyricsVisualizer.music")
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }
    private let client = AppleEventClient(bundleID: PlayerKind.music.bundleID)

    func permission(ask: Bool) -> PermissionStatus {
        PermissionStatus(client.permissionStatus(ask: ask))
    }

    func readPosition() throws(PlayerError) -> PositionSample {
        var sample = try client.readPosition(trackIDKey: "persistentID")
        if sample.trackID == nil {  // see readTrack: fall back to the same ID it builds
            sample.trackID = try? fallbackID()
        }
        return sample
    }

    func readTrack() throws(PlayerError) -> TrackInfo {
        // Some properties fail (-1728) for some tracks, so read each one on its own.
        let title = try client.string("name", ofTrack: true)
        let artist = optional("artist")
        let album = optional("album")
        let raw = (try? client.double("duration", ofTrack: true)) ?? 0  // seconds, as a real
        let id = (try? client.string("persistentID", ofTrack: true)) ?? "\(title)|\(artist)|\(raw)"
        return TrackInfo(id: id, title: title, artist: artist, album: album, duration: raw, rawDuration: raw)
    }

    /// For tracks without a `persistent ID`: title + artist + duration is unique enough.
    private func fallbackID() throws(PlayerError) -> String {
        let title = try client.string("name", ofTrack: true)
        let duration = (try? client.double("duration", ofTrack: true)) ?? 0
        return "\(title)|\(optional("artist"))|\(duration)"
    }

    private func optional(_ key: String) -> String {
        do {
            return try client.string(key, ofTrack: true)
        } catch {
            spikeLog.error("Music track \(key, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            return ""
        }
    }

    func playPause() throws(PlayerError) {
        try client.command("playpause")
    }

    func nextTrack() throws(PlayerError) {
        try client.command("nextTrack")
    }

    func previousTrack() throws(PlayerError) {
        try client.command("previousTrack")
    }

    func seek(to seconds: Double) throws(PlayerError) {
        try client.set("playerPosition", to: seconds)
    }

    func readVolume() -> Int? {
        guard let v = try? client.double("soundVolume") else { return nil }
        return min(max(Int(v.rounded()), 0), 100)
    }

    func setVolume(_ volume: Int) throws(PlayerError) {
        try client.set("soundVolume", to: min(max(volume, 0), 100))
    }

    /// Music hands over the artwork itself, so no network is needed.
    func readArtwork() -> ArtworkSource? {
        client.artworkData().map(ArtworkSource.data)
    }
}
