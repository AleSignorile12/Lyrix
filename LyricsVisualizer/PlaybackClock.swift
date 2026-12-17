import Foundation

/// Predicts the player's position between real readings.
///
/// The clock keeps one *anchor*: "at time T the song was at position P".
/// While playing, the position now is P + (now − T). It never adds up timer
/// ticks, so a late timer, App Nap or a sleeping Mac can't make it drift (risk A12).
struct PlaybackClock {
    /// Re-anchor when the prediction is off by more than this (risk C1).
    /// Measured with Spotify: reading jitter is about ±1–4 ms, while track start can leave
    /// a ~48 ms offset. 30 ms catches that immediately without false snaps from jitter.
    static let snapThreshold = 0.03

    private(set) var anchorPosition: Double = 0
    private(set) var anchorTime = ContinuousClock.now
    private(set) var isRunning = false
    /// Right after Play or a seek, the player reports a position that hasn't started
    /// moving yet (Spotify: 145–175 ms late, measured). So every snap while playing
    /// is confirmed by re-anchoring on the next reading too.
    private(set) var needsConfirmation = false
    private var lastReading: Double?

    struct Anchor: Hashable {
        var position: Double
        var time: ContinuousClock.Instant
        var isRunning: Bool
    }

    /// Changes only when the clock re-anchors, so views can restart their timers on it.
    var anchor: Anchor { Anchor(position: anchorPosition, time: anchorTime, isRunning: isRunning) }

    /// The predicted position, in seconds. Frozen while paused (risk C8).
    func position(at now: ContinuousClock.Instant = .now) -> Double {
        guard isRunning else { return anchorPosition }
        return anchorPosition + (now - anchorTime).seconds
    }

    /// Compares the prediction with a real reading and re-anchors if needed.
    /// - Returns: the error (predicted − real, in seconds; positive = clock ahead)
    ///   and whether the clock snapped to the reading.
    mutating func sync(to sample: PositionSample, force: Bool = false) -> (error: Double, snapped: Bool) {
        // Risk C3: "playing" but the position hasn't moved since the last reading
        // means buffering (Music: ~1.5 s at song start; Spotify: right after Play).
        // Treat it as paused so the clock doesn't run ahead and jump back.
        let stalled = sample.position == lastReading
        lastReading = sample.position
        let isPlaying = sample.state == .playing && !stalled
        let error = position(at: sample.sampledAt) - sample.position
        let confirming = needsConfirmation
        let snap = force || confirming || isPlaying != isRunning || abs(error) > Self.snapThreshold
        needsConfirmation = snap && isPlaying && !confirming
        if snap {
            anchorPosition = sample.position
            anchorTime = sample.sampledAt
            isRunning = isPlaying
        }
        return (error, snap)
    }

    mutating func stop() {
        anchorPosition = position()
        anchorTime = .now
        isRunning = false
    }
}
