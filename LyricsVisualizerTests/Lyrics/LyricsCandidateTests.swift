import Testing
@testable import LyricsVisualizer

/// Risk B3: what choosing another LRCLIB result does, and the order they're listed in.
struct LyricsCandidateTests {
    func candidate(_ id: Int, duration: Double, synced: Bool = true, plain: Bool = true,
                   instrumental: Bool = false) -> LyricsCandidate {
        LyricsCandidate(id: id, title: "Song", artist: "Artist", album: "", duration: duration,
                        syncedLyrics: synced ? "[00:01.00]a" : nil, plainLyrics: plain ? "a" : nil,
                        instrumental: instrumental)
    }

    @Test func sameLengthIsTheSameRecording() {
        #expect(candidate(1, duration: 201.5).result(for: 200) == .synced(lrc: "[00:01.00]a"))
    }

    @Test func otherLengthIsMarkedAsAnotherVersion() {
        // Unlike the automatic match, a picked result is used whatever its length, with the note.
        #expect(candidate(1, duration: 230).result(for: 200)
                == .syncedOtherVersion(lrc: "[00:01.00]a", durationDifference: 30))
    }

    @Test func plainAndInstrumental() {
        #expect(candidate(1, duration: 200, synced: false).result(for: 200) == .plain("a"))
        #expect(candidate(1, duration: 200, synced: false, plain: false, instrumental: true).result(for: 200) == .instrumental)
    }

    @Test func closestFirstThenSyncedFirst() {
        let list = [candidate(1, duration: 210), candidate(2, duration: 200.2, synced: false),
                    candidate(3, duration: 199.9), candidate(4, duration: 195)]
        #expect(LyricsCandidate.sorted(list, near: 200).map(\.id) == [3, 2, 4, 1])
    }
}
