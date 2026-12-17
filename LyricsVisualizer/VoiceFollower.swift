import CryptoKit
import Foundation
import Observation

/// "Follow the singer": retimes the words of line-synced songs to the voice in the
/// player's sound. Off until the user turns it on (macOS then asks for permission).
@Observable
final class VoiceFollower {
    enum Status: Equatable {
        case off, waiting, listening
        case notNeeded  // the lyrics already have real word times
        case failed(String)
    }

    var isOn = UserDefaults.standard.bool(forKey: Pref.followVoice) {
        didSet { UserDefaults.standard.set(isOn, forKey: Pref.followVoice) }
    }
    private(set) var status = Status.off

    private let model: PlayerModel
    private let lyrics: LyricsStore
    private let listener = VoiceListener()
    private let store = VoiceStore()
    @ObservationIgnored private var session: VoiceSession?
    /// The song and lyrics `session` is for. Pausing keeps both, so nothing jumps.
    @ObservationIgnored private var sessionSong: Song?
    @ObservationIgnored private var songOffset = 0.0
    @ObservationIgnored private var chunks = 0
    @ObservationIgnored private var voicedFrames = 0

    private struct Song: Equatable {
        var query: LyricsQuery?
        var lyricsID: Int  // new lyrics for the same song (another file, another choice)
        var offset: Double
    }

    /// What decides whether, and to what, the app listens.
    private struct Target: Equatable {
        var kind: PlayerKind?
        var song: Song
        var needsVoice: Bool
        var isPlaying: Bool
        var isOn: Bool
    }

    init(model: PlayerModel, lyrics: LyricsStore) {
        self.model = model
        self.lyrics = lyrics
    }

    /// Runs for the app's whole life, like polling.
    func run() async {
        var song: Task<Void, Never>?
        var last: Target?
        for await target in Observations({ [self] in self.target }) {
            guard target != last else { continue }
            last = target
            song?.cancel()
            await song?.value
            song = Task { await follow(target) }
        }
    }

    private var target: Target {
        Target(kind: model.activeKind,
               song: Song(query: lyrics.currentQuery, lyricsID: lyrics.lyricsID, offset: lyrics.offset),
               needsVoice: lyrics.estimatedWords != nil, isPlaying: model.clock.isRunning, isOn: isOn)
    }

    private func follow(_ target: Target) async {
        guard target.isOn else {
            if session != nil { session = nil; sessionSong = nil; lyrics.restoreEstimates() }
            status = .off
            return
        }
        guard let query = target.song.query, let kind = target.kind, kind != .demo else { status = .waiting; return }
        guard target.needsVoice, let words = lyrics.estimatedWords else {
            status = lyrics.words == nil ? .waiting : .notNeeded
            return
        }
        // Times are kept in the player's time; the song's own offset moves the lyrics.
        let key = VoiceStore.key(for: query, lines: words.lines)
        if session == nil || sessionSong != target.song {
            let offset = target.song.offset
            let activity = await store.activity(for: key)
            guard !Task.isCancelled else { return }
            songOffset = offset
            sessionSong = target.song
            let new = VoiceSession(lines: words.lines.map { line in
                var moved = line.delayed(by: -offset)
                moved.start -= offset
                moved.end -= offset
                return moved
            }, activity: activity)
            session = new
            publish(Dictionary(uniqueKeysWithValues: new.lines.enumerated().map { ($0.offset, $0.element) }))
        }
        guard target.isPlaying, !Task.isCancelled else { status = .waiting; return }

        do {
            let stream = try listener.start(bundleID: kind.bundleID)
            status = .listening
            (chunks, voicedFrames) = (0, 0)
            for await chunk in stream {
                guard !Task.isCancelled else { break }
                hear(chunk)
            }
        } catch {
            status = .failed("macOS didn't let the app hear \(kind.rawValue). Check System Settings → Privacy & Security → Screen & System Audio Recording.")
            spikeLog.error("voice: can't listen: \(String(describing: error), privacy: .public)")
        }
        listener.stop()
        if status == .listening { status = .waiting }
        if let session {
            let known = session.knownCount
            spikeLog.info("voice: stopped, chunks=\(self.chunks) voiced=\(self.voicedFrames) lines known=\(known)/\(session.lines.count) pace=\(session.pace ?? 0, format: .fixed(precision: 2))")
            await store.save(session.activity, for: key)
        }
    }

    private func hear(_ chunk: VoiceListener.Chunk) {
        chunks += 1
        let clock = model.clock
        guard clock.isRunning else { return }
        let start = clock.position(at: chunk.start)
        let shownAt = clock.position() + lyrics.globalOffset + WordTiming.leadIn
        for (index, voiced) in chunk.voiced.enumerated() {
            if voiced { voicedFrames += 1 }
            let from = start + Double(index) * VoiceDetector.frame
            guard from >= 0, let changes = session?.hear(from: from, to: from + VoiceDetector.frame, voiced: voiced,
                                                            shownAt: shownAt) else { continue }
            if !changes.isEmpty { publish(changes) }
        }
    }

    private func publish(_ lines: [Int: WordLine]) {
        lyrics.retime(lines.mapValues { line in
            var moved = line.delayed(by: songOffset)
            moved.start += songOffset
            moved.end += songOffset
            return moved
        })
    }
}

/// When somebody sings, per song, saved on this Mac only. Times, never audio.
actor VoiceStore {
    private let folder: URL

    init(folder: URL = URL.cachesDirectory.appending(path: "Voice", directoryHint: .isDirectory)) {
        self.folder = folder
    }

    /// Per song and lyrics: other lyrics can be for another version of the song.
    nonisolated static func key(for query: LyricsQuery, lines: [WordLine]) -> String {
        let starts = lines.map { String(Int(($0.start * 100).rounded())) }.joined(separator: ",")
        return SHA256.hash(data: Data("v1|\(query.storageKey)|\(starts)".utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func activity(for key: String) -> VoiceActivity {
        (try? Data(contentsOf: file(key))).flatMap { try? JSONDecoder().decode(VoiceActivity.self, from: $0) } ?? VoiceActivity()
    }

    func save(_ activity: VoiceActivity, for key: String) {
        guard !activity.heard.isEmpty, let data = try? JSONEncoder().encode(activity) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file(key), options: .atomic)
    }

    private func file(_ key: String) -> URL { folder.appending(path: "\(key).json") }
}
