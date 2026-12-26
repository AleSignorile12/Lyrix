import Foundation
import Testing
@testable import LyricsVisualizer

/// Answers LRCLIB requests from a script instead of the network.
nonisolated final class FakeLRCLIB: URLProtocol, @unchecked Sendable {
    /// Each request takes the next response: (status, headers, body).
    nonisolated(unsafe) static var script: [(Int, [String: String], String)] = []
    nonisolated(unsafe) static var requests = 0
    static let lock = NSLock()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let (status, headers, body) = Self.lock.withLock {
            Self.requests += 1
            return Self.script.isEmpty ? (404, [:], "") : Self.script.removeFirst()
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

/// Risk B6: rate limits, server errors and automatic retries. Serialized: they share FakeLRCLIB.
@Suite(.serialized)
struct RetryTests {
    let song = LyricsQuery(title: "Retry Song \(UUID().uuidString)", artist: "Test", duration: 100)
    let synced = #"{"duration":100,"syncedLyrics":"[00:01.00]hello"}"#

    func client(_ script: [(Int, [String: String], String)]) -> LRCLIBClient {
        FakeLRCLIB.lock.withLock { FakeLRCLIB.script = script; FakeLRCLIB.requests = 0 }
        return LRCLIBClient(protocolClasses: [FakeLRCLIB.self])
    }

    @Test func rateLimitCarriesRetryAfter() async {
        let lrclib = client([(429, ["Retry-After": "30"], "")])
        await #expect(throws: LyricsError.rateLimited(retryAfter: 30)) { try await lrclib.lyrics(for: song) }
    }

    /// "2 MUCH $", 26 Dec: the exact answer has no times, another record does.
    @Test func looksFurtherThanLyricsWithoutTimes() async throws {
        let lrclib = client([(200, [:], #"{"duration":100,"plainLyrics":"hello"}"#), (200, [:], "[\(synced)]")])
        #expect(try await lrclib.lyrics(for: song) == .synced(lrc: "[00:01.00]hello"))
    }

    @Test func keepsLyricsWithoutTimesWhenNothingIsBetter() async throws {
        let lrclib = client([(200, [:], #"{"duration":100,"plainLyrics":"hello"}"#), (200, [:], "[]")])
        #expect(try await lrclib.lyrics(for: song) == .plain("hello"))
    }

    @Test func serverErrorIsReported() async {
        let lrclib = client([(503, [:], "")])
        await #expect(throws: LyricsError.http(503)) { try await lrclib.lyrics(for: song) }
    }

    @Test func retryAfterAcceptsSecondsAndDates() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(LRCLIBClient.seconds(retryAfter: "12", now: now) == 12)
        #expect(LRCLIBClient.seconds(retryAfter: "99999", now: now) == 600)  // capped
        let later = now.addingTimeInterval(45)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        #expect(LRCLIBClient.seconds(retryAfter: formatter.string(from: later), now: now) == 45)
        #expect(LRCLIBClient.seconds(retryAfter: "soon", now: now) == nil)
        #expect(LRCLIBClient.seconds(retryAfter: nil, now: now) == nil)
    }

    @Test func storeRetriesUntilItWorks() async throws {
        let folder = URL.temporaryDirectory.appending(path: "RetryTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let lrclib = client([(503, [:], ""), (503, [:], ""), (200, [:], synced)])
        let store = LyricsStore(cache: LyricsCache(folder: folder), client: lrclib, retryDelays: [0.05, 0.05, 0.05])
        let track = TrackInfo(id: "t", title: song.title, artist: song.artist, album: "", duration: 100, rawDuration: 100)

        await store.load(for: track)

        #expect(store.hasSyncedLyrics)
        #expect(store.nextRetry == nil)
        #expect(FakeLRCLIB.lock.withLock { FakeLRCLIB.requests } == 3)
    }

    @Test func storeGivesUpAfterTheLastTry() async {
        let folder = URL.temporaryDirectory.appending(path: "RetryTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let lrclib = client(Array(repeating: (503, [:], ""), count: 10))
        let store = LyricsStore(cache: LyricsCache(folder: folder), client: lrclib, retryDelays: [0.01, 0.01])
        let track = TrackInfo(id: "t", title: song.title, artist: song.artist, album: "", duration: 100, rawDuration: 100)

        await store.load(for: track)

        #expect(store.state == .failed("LRCLIB answered with error 503."))
        #expect(store.nextRetry == nil)
        #expect(FakeLRCLIB.lock.withLock { FakeLRCLIB.requests } == 3)  // first try + 2 retries
    }

    @Test func changingTrackStopsTheWaiting() async {
        let folder = URL.temporaryDirectory.appending(path: "RetryTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let lrclib = client(Array(repeating: (503, [:], ""), count: 10))
        let store = LyricsStore(cache: LyricsCache(folder: folder), client: lrclib, retryDelays: [30])
        let track = TrackInfo(id: "t", title: song.title, artist: song.artist, album: "", duration: 100, rawDuration: 100)

        let task = Task { await store.load(for: track) }
        try? await Task.sleep(for: .milliseconds(200))
        task.cancel()  // what SwiftUI does when .task(id:) changes
        let started = ContinuousClock.now
        await task.value
        #expect(ContinuousClock.now - started < .seconds(1))  // didn't sit out the 30 s
        #expect(FakeLRCLIB.lock.withLock { FakeLRCLIB.requests } == 1)
    }
}
