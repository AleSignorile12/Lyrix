import Foundation

/// Where a player's artwork comes from: the image itself (Music, over Apple Events)
/// or a link to it (Spotify gives an `artwork url` on its own image server).
nonisolated enum ArtworkSource: Sendable, Equatable {
    case data(Data)
    case url(URL)
}

/// Downloads Spotify album art (approved by the owner on 11 Dec). Only from Spotify's
/// image host, over HTTPS, no cookies, generic User-Agent. Nothing about the user is
/// sent; the request is the image link Spotify itself handed over.
nonisolated struct ArtworkLoader: Sendable {
    static let allowedHosts: Set<String> = ["i.scdn.co"]
    /// Album art is about 640×640 JPEG, well under this.
    static let maxBytes = 5_000_000

    private let session: URLSession

    init(protocolClasses: [AnyClass]? = nil) {
        let config = URLSessionConfiguration.ephemeral
        config.httpAdditionalHeaders = ["User-Agent": "LyricsVisualizer/0.1 (student project)"]
        config.timeoutIntervalForRequest = 10
        config.httpCookieStorage = nil
        if let protocolClasses { config.protocolClasses = protocolClasses }
        session = URLSession(configuration: config)
    }

    static func isAllowed(_ url: URL) -> Bool {
        url.scheme == "https" && allowedHosts.contains(url.host() ?? "")
    }

    /// The image data, or nil (wrong host, offline, error, too big, Plan B build).
    @concurrent func load(_ url: URL) async -> Data? {
        #if OFFLINE_ONLY
        return nil
        #else
        guard Self.isAllowed(url),
              let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              data.count <= Self.maxBytes else { return nil }
        return data
        #endif
    }
}
