import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A pretend player for Demo mode (risks F2 and G3): it "plays" `DemoSong` on its own
/// clock, so the sync can be shown with no music app, no permission and no network.
/// It goes through exactly the same `PlayerSource` → clock → view path as Spotify.
actor DemoSource: PlayerSource {
    nonisolated let kind = PlayerKind.demo

    private var anchorPosition = 0.0
    private var anchorTime = ContinuousClock.now
    private var isPlaying = false

    func permission(ask: Bool) -> PermissionStatus { .granted }

    /// Starts the song from the top.
    func restart() {
        anchorPosition = 0
        anchorTime = .now
        isPlaying = true
    }

    func stop() {
        anchorPosition = position(at: .now)
        isPlaying = false
    }

    func readPosition() -> PositionSample {
        let now = ContinuousClock.now
        return PositionSample(state: isPlaying ? .playing : .paused, position: position(at: now),
                              trackID: DemoSong.id, sampledAt: now,
                              positionLatency: .zero, totalLatency: .zero)
    }

    func readTrack() -> TrackInfo {
        TrackInfo(id: DemoSong.id, title: DemoSong.title, artist: DemoSong.artist, album: "Demo",
                  duration: DemoSong.duration, rawDuration: DemoSong.duration)
    }

    func playPause() {
        anchorPosition = position(at: .now)
        anchorTime = .now
        isPlaying.toggle()
    }

    func nextTrack() {
        restart()
    }

    func previousTrack() {
        seek(to: 0)
    }

    private var volume = 80

    func readVolume() -> Int? { volume }

    func setVolume(_ volume: Int) {
        self.volume = min(max(volume, 0), 100)
    }

    func readArtwork() -> ArtworkSource? { DemoSong.artwork.map(ArtworkSource.data) }

    func seek(to seconds: Double) {
        anchorPosition = min(max(0, seconds), DemoSong.duration)
        anchorTime = .now
    }

    /// Same idea as `PlaybackClock`: anchor + elapsed time. Loops at the end.
    private func position(at now: ContinuousClock.Instant) -> Double {
        guard isPlaying else { return anchorPosition }
        let elapsed = anchorPosition + (now - anchorTime).seconds
        return elapsed.truncatingRemainder(dividingBy: DemoSong.duration)
    }
}

/// A short song written for this app, so the demo needs no licensed lyrics.
nonisolated enum DemoSong {
    /// Cover for the demo song: a flat sunset drawn in code, so the demo still needs
    /// no asset, network or licence. PNG data, made once.
    static let artwork: Data? = {
        let n = 600
        guard let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        func rgb(_ hex: UInt32) -> CGColor {
            CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        let size = CGFloat(n)
        ctx.setFillColor(rgb(0x2B2147)); ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        // sky bands, flat
        for (i, color) in [0x3A2A5E, 0x55306B, 0x7A3A6E].enumerated() {
            ctx.setFillColor(rgb(UInt32(color)))
            ctx.fill(CGRect(x: 0, y: 0, width: size, height: size * (0.62 - CGFloat(i) * 0.12)))
        }
        // sun
        ctx.setFillColor(rgb(0xFFA36C))
        ctx.fillEllipse(in: CGRect(x: size * 0.30, y: size * 0.30, width: size * 0.40, height: size * 0.40))
        // hills, back to front
        for (color, h, phase) in [(0x4A2C5E, 0.40, 0.0), (0x2E1E45, 0.30, 1.7), (0x1B1430, 0.20, 3.1)] {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0, y: 0))
            for x in stride(from: 0.0, through: size, by: 4) {
                path.addLine(to: CGPoint(x: x, y: size * (h + 0.05 * sin(x / size * 5 + phase))))
            }
            path.addLine(to: CGPoint(x: size, y: 0)); path.closeSubpath()
            ctx.setFillColor(rgb(UInt32(color))); ctx.addPath(path); ctx.fillPath()
        }
        guard let image = ctx.makeImage() else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }()

    static let id = "demo:sync-tour"
    static let title = "Sync Tour"
    static let artist = "Lyrix Demo"
    static let duration = 64.0

    static let lrc = """
    [ti:Sync Tour]
    [00:01.50]This is a demo of Lyrix
    [00:04.50]No music app, no internet needed
    [00:07.50]Each line lights up right on time
    [00:10.50]and stays in the middle of the window
    [00:13.50]Click any line to jump straight to it
    [00:17.00]If the words come late, press plus
    [00:20.50]If they come early, press minus
    [00:24.00]The fix is remembered for each song
    [00:27.50]
    [00:33.00]Back after a short instrumental break
    [00:36.50]Scroll up to read ahead if you like
    [00:40.00]then wait, and the view comes back here
    [00:43.50]Make the text bigger with Command plus
    [00:47.00]or smaller again with Command minus
    [00:50.50]Pause, and everything waits for you
    [00:54.00]Play, and it carries on from there
    [00:57.50]That's the tour, and now it starts again
    """
}
