import Foundation
import Testing
@testable import LyricsVisualizer

/// Answers every request with `status` and three bytes, and counts requests.
nonisolated final class FakeImageServer: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var requests: [URLRequest] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requests.append(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data([1, 2, 3]))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite(.serialized)
struct ArtworkLoaderTests {
    let loader = ArtworkLoader(protocolClasses: [FakeImageServer.self])

    init() {
        FakeImageServer.status = 200
        FakeImageServer.requests = []
    }

    @Test func downloadsFromSpotifysImageHost() async throws {
        let data = await loader.load(try #require(URL(string: "https://i.scdn.co/image/abc123")))
        #expect(data == Data([1, 2, 3]))
        let request = try #require(FakeImageServer.requests.first)
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "LyricsVisualizer/0.1 (student project)")
        #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
    }

    @Test(arguments: ["https://example.com/image.jpg", "http://i.scdn.co/image/abc", "file:///etc/hosts",
                      "https://i.scdn.co.evil.com/image/abc"])
    func refusesAnyOtherPlace(link: String) async throws {
        let url = try #require(URL(string: link))
        #expect(!ArtworkLoader.isAllowed(url))
        #expect(await loader.load(url) == nil)
        #expect(FakeImageServer.requests.isEmpty)  // nothing was even sent
    }

    @Test func givesNothingOnAnError() async throws {
        FakeImageServer.status = 404
        #expect(await loader.load(try #require(URL(string: "https://i.scdn.co/image/missing"))) == nil)
    }
}
