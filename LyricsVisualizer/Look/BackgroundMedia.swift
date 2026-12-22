import AppKit
import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

/// The user's own background: a picture, or a video playing silently on a loop.
enum BackgroundMedia {
    case picture(NSImage)
    /// The copy in the app's folder, and a frame of it for the settings tile (nil until made).
    case video(URL, poster: NSImage?)

    var poster: NSImage? {
        switch self {
        case .picture(let image): image
        case .video(_, let poster): poster
        }
    }

    var isVideo: Bool { if case .video = self { true } else { false } }
}

/// Keeps a copy of the chosen picture or video in the app's own folder, so it stays even if
/// the original moves, and nothing outside needs to stay open.
enum BackgroundStore {
    private static var folder: URL {
        URL.applicationSupportDirectory.appending(path: "LyricsVisualizer", directoryHint: .isDirectory)
    }
    private static let name = "background-picture"
    private static let videoName = "background-video"

    private static func saved() -> URL? {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.first { $0.lastPathComponent == name || $0.deletingPathExtension().lastPathComponent == videoName }
    }

    static func load() -> BackgroundMedia? {
        guard let url = saved() else { return nil }
        if url.deletingPathExtension().lastPathComponent == videoName { return .video(url, poster: nil) }
        guard let data = try? Data(contentsOf: url), let image = NSImage(data: data) else { return nil }
        return .picture(image)
    }

    /// Copies what the user chose. Nil if it's neither a picture nor a video AVFoundation can play.
    static func store(from url: URL) -> BackgroundMedia? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let type = UTType(filenameExtension: url.pathExtension)
        if type?.conforms(to: .movie) == true || type?.conforms(to: .video) == true {
            let target = folder.appending(path: videoName).appendingPathExtension(url.pathExtension.lowercased())
            remove()
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard (try? FileManager.default.copyItem(at: url, to: target)) != nil else { return nil }
            return .video(target, poster: nil)
        }
        guard let data = try? Data(contentsOf: url), let image = NSImage(data: data), image.isValid else { return nil }
        remove()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: folder.appending(path: name), options: .atomic)
        return .picture(image)
    }

    static func remove() {
        while let url = saved() { try? FileManager.default.removeItem(at: url) }
    }

    /// A frame a second in, for the settings tile.
    static func poster(of url: URL) async -> NSImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 480, height: 480)
        guard let (image, _) = try? await generator.image(at: CMTime(seconds: 1, preferredTimescale: 600)) else { return nil }
        return NSImage(cgImage: image, size: .zero)
    }
}

/// The chosen picture or video filling the stage, darkened so the words stay readable on top.
struct BackgroundMediaView: View {
    let media: BackgroundMedia
    /// 0…1: how much darker than the picture itself.
    let darken: Double
    /// Coloured instead of plain dark, when one was picked.
    var tint: AlbumColor.RGB? = nil
    /// Videos play while the song plays and hold still while it's paused.
    var isPlaying = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            Group {
                switch media {
                case .picture(let image):
                    Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
                case .video(let url, let poster):
                    LoopingVideo(url: url, isPlaying: isPlaying && !reduceMotion)
                        .background { if let poster { Image(nsImage: poster).resizable().scaledToFill() } }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
            .overlay {
                if let tint {
                    // The colour laid over the picture, then the darkening on top: the
                    // picture takes its hue and the words keep their contrast.
                    tint.color.blendMode(.color)
                }
            }
            .overlay((tint?.withLuminance(0.012).color ?? .black).opacity(darken))
        }
        .accessibilityHidden(true)
    }
}

/// A silent video on a loop, filling its frame.
private struct LoopingVideo: NSViewRepresentable {
    let url: URL
    let isPlaying: Bool

    func makeNSView(context: Context) -> PlayerView { PlayerView(url: url) }

    func updateNSView(_ view: PlayerView, context: Context) {
        if view.url != url { view.load(url) }
        view.setPlaying(isPlaying)
    }

    static func dismantleNSView(_ view: PlayerView, coordinator: ()) { view.stop() }

    final class PlayerView: NSView {
        private(set) var url: URL
        private let player = AVQueuePlayer()
        private var looper: AVPlayerLooper?
        private let playerLayer = AVPlayerLayer()

        init(url: URL) {
            self.url = url
            super.init(frame: .zero)
            wantsLayer = true
            player.isMuted = true
            player.preventsDisplaySleepDuringVideoPlayback = false
            playerLayer.player = player
            playerLayer.videoGravity = .resizeAspectFill
            layer?.addSublayer(playerLayer)
            load(url)
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        func load(_ url: URL) {
            self.url = url
            player.removeAllItems()
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        }

        func setPlaying(_ playing: Bool) {
            if playing, player.rate == 0 { player.play() } else if !playing, player.rate != 0 { player.pause() }
        }

        func stop() {
            player.pause()
            looper = nil
            player.removeAllItems()
        }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            playerLayer.frame = bounds
            CATransaction.commit()
        }
    }
}
