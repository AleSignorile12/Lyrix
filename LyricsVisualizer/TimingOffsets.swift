import Foundation

/// The per-song timing offset (Core #7), remembered on this Mac.
///
/// Community lyrics are often 0.2–0.5 s off, and a slightly different version of
/// a song can be off by more, so the user fixes it once and it stays fixed.
struct TimingOffsets {  // main actor only, like the UI that changes it
    static let step = 0.1
    static let range = -10.0...10.0
    private static let defaultsKey = "timingOffsets"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Seconds; positive shows the lyrics earlier.
    func offset(for query: LyricsQuery) -> Double {
        stored[query.storageKey] ?? 0
    }

    func setOffset(_ offset: Double, for query: LyricsQuery) {
        var all = stored
        all[query.storageKey] = offset == 0 ? nil : offset  // don't keep zeros around
        defaults.set(all, forKey: Self.defaultsKey)
    }

    /// Adds `delta`, rounds to the step (no 0.30000000000000004) and clamps.
    static func adjusted(_ offset: Double, by delta: Double) -> Double {
        // Divide by the steps per second (10) instead of multiplying by 0.1:
        // 3 / 10 is exactly 0.3, but 3 * 0.1 is 0.30000000000000004.
        let stepsPerSecond = (1 / step).rounded()
        let value = ((offset + delta) * stepsPerSecond).rounded() / stepsPerSecond
        return min(max(value, range.lowerBound), range.upperBound)
    }

    private var stored: [String: Double] {
        defaults.dictionary(forKey: Self.defaultsKey) as? [String: Double] ?? [:]
    }
}
