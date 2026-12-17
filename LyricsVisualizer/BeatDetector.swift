import Foundation

/// Follows the music's energy: primarily the bass/kick (< ~120 Hz), plus the predominant
/// lead instrument (250–3500 Hz, e.g. a guitar solo, synth lead, or vocal riff) when it
/// stands out. Gives a level (`kick`, 0…1, for brightness) and beat moments (for steps).
/// Runs on the audio queue, a few multiplications per sample.
nonisolated struct BeatDetector {
    /// At most this often, so the light never strobes: under 3 changes a second (WCAG 2.3.1).
    static let minimumGap = 0.34

    let sampleRate: Double
    private let hop: Int
    private let hopSeconds: Double

    // Band 1 (Primary): 2-pole low-pass at ~120 Hz (kick drum & bass).
    private let lowPass: Float
    private var low1: Float = 0, low2: Float = 0
    private var hopEnergy: Float = 0

    // Band 2 (Lead / predominant instrument): band-pass ~250–3500 Hz (guitar solo, keys, lead).
    private let leadHighAlpha: Float
    private let leadLowPass: Float
    private var prevSample: Float = 0
    private var leadHP: Float = 0
    private var leadMid: Float = 0
    private var leadHopEnergy: Float = 0

    private var hopFill = 0
    private var average: Float = 0
    private var leadAverage: Float = 0
    private var hops = 0
    private var previous: Float = 0
    private var previousLead: Float = 0
    private var sinceBeat = 10.0

    /// 0…1, jumps on a bass hit or lead solo phrase and fades smoothly in ~0.15 s.
    private(set) var kick: Float = 0
    /// True if anything above silence came in lately: an all-zero tap means no permission.
    private(set) var heardSound = false

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        hop = max(64, Int(sampleRate * 0.0116))
        hopSeconds = Double(hop) / sampleRate
        lowPass = Float(1 - exp(-2 * Double.pi * 120 / sampleRate))
        leadHighAlpha = Float(exp(-2 * Double.pi * 250 / sampleRate))
        leadLowPass = Float(1 - exp(-2 * Double.pi * 3500 / sampleRate))
    }

    /// - Parameter sample: the mono sample at an index, 0..<count.
    /// - Returns: how far into these samples each beat fell, in seconds.
    mutating func hear(count: Int, sample: (Int) -> Float) -> [Double] {
        var beats: [Double] = []
        for index in 0..<count {
            let x = sample(index)
            // Bass (< 120 Hz)
            low1 += lowPass * (x - low1)
            low2 += lowPass * (low1 - low2)
            hopEnergy += low2 * low2

            // Lead instrument (250–3500 Hz)
            leadHP = leadHighAlpha * (leadHP + x - prevSample)
            prevSample = x
            leadMid += leadLowPass * (leadHP - leadMid)
            leadHopEnergy += leadMid * leadMid

            hopFill += 1
            guard hopFill == hop else { continue }
            let bassEnergy = hopEnergy / Float(hop)
            let leadEnergy = leadHopEnergy / Float(hop)
            hopEnergy = 0
            leadHopEnergy = 0
            hopFill = 0
            if bassEnergy > 1e-9 || leadEnergy > 1e-9 { heardSound = true }
            if step(bass: bassEnergy, lead: leadEnergy) { beats.append(Double(index + 1) / sampleRate) }
        }
        return beats
    }

    /// One ~12 ms hop. True when a bass kick or predominant lead note attack starts here.
    private mutating func step(bass energy: Float, lead leadEnergy: Float) -> Bool {
        sinceBeat += hopSeconds
        let bassRatio = hops == 0 ? 1 : energy / max(average, 1e-7)
        let leadRatio = hops == 0 ? 1 : leadEnergy / max(leadAverage, 1e-7)

        // Running ~1.5 s average for each band; plain mean during startup so it settles at once.
        hops += 1
        let alpha = Float(max(hopSeconds / 1.5, 1 / Double(hops)))
        average += (energy - average) * alpha
        leadAverage += (leadEnergy - leadAverage) * alpha

        // Primary: bass/kick punch.
        let bassKick = min(max((bassRatio - 1) / 1.5, 0), 1)
        let bassBeat = energy > 1e-6 && bassRatio > 1.6 && energy > previous * 1.2

        // Secondary: predominant lead instrument (e.g. guitar solo when mid-band leads).
        let leadShare = leadEnergy / max(energy + leadEnergy, 1e-7)
        let leadActive = leadEnergy > 1e-5 && leadShare > 0.45
        let leadPulse = leadActive ? min(max((leadRatio - 1) / 1.8, 0), 1) * leadShare * 0.85 : 0
        let leadBeat = leadEnergy > 1e-5 && leadEnergy > energy * 0.8 && leadRatio > 1.55 && leadEnergy > previousLead * 1.25

        let targetLevel = max(bassKick, leadPulse)
        kick = max(targetLevel, kick * Float(exp(-hopSeconds / 0.15)))

        let isBeat = (bassBeat || leadBeat) && sinceBeat >= Self.minimumGap
        previous = energy
        previousLead = leadEnergy
        if isBeat { sinceBeat = 0 }
        return isBeat
    }
}
