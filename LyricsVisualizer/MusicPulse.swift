import AVFoundation
import Observation
import QuartzCore
import Synchronization

/// "Move to the music": the moving light hears the player's sound (the same macOS
/// permission as Follow the singer) and keeps time with its kick drum. Off until the user
/// turns it on, and only listening while a moving light is on screen and a song plays.
/// Keeps nothing but a level and a beat count.
@Observable
final class MusicPulse {
    enum Status: Equatable {
        case off, waiting, listening
        case silent   // the tap works but brings silence: almost always the permission
        case failed
    }

    var isOn = UserDefaults.standard.bool(forKey: Pref.visualMusic) {
        didSet { UserDefaults.standard.set(isOn, forKey: Pref.visualMusic) }
    }
    private(set) var status = Status.off
    /// Moving lights on screen (the stage, the Mini Player, the preview).
    var viewers = 0

    /// Read by the light's renderer at every frame, from any thread.
    let levels = PulseLevels()

    private let model: PlayerModel
    private let tap = PlayerAudioTap()

    private struct Target: Equatable {
        var isOn: Bool
        var isShown: Bool
        var kind: PlayerKind?
        var isPlaying: Bool
    }

    init(model: PlayerModel) { self.model = model }

    func run() async {
        var listening: Task<Void, Never>?
        var last: Target?
        for await target in Observations({ [self] in
            Target(isOn: isOn, isShown: viewers > 0, kind: model.activeKind, isPlaying: model.clock.isRunning)
        }) {
            guard target != last else { continue }
            last = target
            listening?.cancel()
            await listening?.value
            listening = Task { await listen(target) }
        }
    }

    private func listen(_ target: Target) async {
        guard target.isOn else { status = .off; return }
        guard target.isShown, target.isPlaying, let kind = target.kind, kind != .demo else {
            status = .waiting
            return
        }
        let levels = levels
        tap.onBuffer = Self.makeBufferHandler(levels: levels)
        do {
            try tap.start(bundleIDs: [kind.bundleID])
        } catch {
            status = .failed
            spikeLog.error("pulse: can't listen: \(String(describing: error), privacy: .public)")
            tap.onBuffer = nil
            return
        }
        status = .listening
        levels.reset()
        // Silence for a few seconds while the song plays means macOS isn't letting us hear.
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { break }
            status = levels.snapshot().heardSound ? .listening : .silent
        }
        tap.stop()
        tap.onBuffer = nil
    }

    /// Built outside `@MainActor` so neither this callback nor its nested closures assert the
    /// main queue when Core Audio invokes them on the background audio queue.
    nonisolated static func makeBufferHandler(levels: PulseLevels) -> (AVAudioPCMBuffer, UInt64) -> Void {
        var detector: BeatDetector?
        return { buffer, hostTime in
            guard let channels = buffer.floatChannelData, buffer.frameLength > 0 else { return }
            if detector == nil { detector = BeatDetector(sampleRate: buffer.format.sampleRate) }
            let count = Int(buffer.frameLength)
            let isStereo = buffer.format.channelCount > 1
            let start = AVAudioTime.seconds(forHostTime: hostTime)
            let beats: [Double]
            if buffer.format.isInterleaved {
                let data = channels[0]
                let ch = Int(buffer.format.channelCount)
                beats = detector!.hear(count: count) {
                    isStereo ? (data[$0 * ch] + data[$0 * ch + 1]) / 2 : data[$0 * ch]
                }
            } else {
                let left = channels[0]
                let right = isStereo ? channels[1] : channels[0]
                let stride = buffer.stride
                beats = detector!.hear(count: count) {
                    (left[$0 * stride] + right[$0 * stride]) / 2
                }
            }
            levels.update(kick: detector!.kick, beatTimes: beats.map { start + $0 },
                          heardSound: detector!.heardSound, at: start)
        }
    }
}

/// The latest level and beat, shared between the audio queue and the renderer.
nonisolated final class PulseLevels: Sendable {
    struct Snapshot: Sendable {
        var kick: Float = 0
        var beats = 0
        /// Host time, in seconds (the clock `CACurrentMediaTime` uses), of the last beat.
        var lastBeat = 0.0
        /// When audio last came in: the renderer ignores levels older than half a second.
        var updated = 0.0
        var heardSound = false

        func isFresh(at now: Double) -> Bool { now - updated < 0.5 }
    }

    private let state = Mutex(Snapshot())

    func update(kick: Float, beatTimes: [Double], heardSound: Bool, at time: Double) {
        state.withLock {
            $0.kick = kick
            $0.beats += beatTimes.count
            if let last = beatTimes.last { $0.lastBeat = last }
            $0.updated = time
            $0.heardSound = $0.heardSound || heardSound
        }
    }

    func reset() { state.withLock { $0.heardSound = false } }

    func snapshot() -> Snapshot { state.withLock { $0 } }
}
