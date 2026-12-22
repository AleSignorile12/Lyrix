import Accelerate
import AudioToolbox
import AVFoundation

/// Hears when somebody sings in the player's sound: player tap → Apple's on-device voice
/// isolation → level → voice / no voice every 20 ms. Keeps no audio.
nonisolated final class VoiceListener: @unchecked Sendable {
    /// Consecutive 20 ms frames, the first one starting at `start`.
    struct Chunk: Sendable {
        var start: ContinuousClock.Instant
        var voiced: [Bool]
    }
    enum ListenerError: Error { case isolation(String) }

    private let tap = PlayerAudioTap()
    private var continuation: AsyncStream<Chunk>.Continuation?

    /// Chunks arrive until `stop()`. All audio work happens on the tap's own queue.
    func start(bundleID: String) throws -> AsyncStream<Chunk> {
        stop()
        let (stream, continuation) = AsyncStream<Chunk>.makeStream(bufferingPolicy: .bufferingNewest(50))
        self.continuation = continuation
        var isolator: Isolator?
        tap.onBuffer = { buffer, hostTime in
            if isolator == nil { isolator = try? Isolator(sampleRate: buffer.format.sampleRate) }
            let age = AVAudioTime.seconds(forHostTime: mach_absolute_time()) - AVAudioTime.seconds(forHostTime: hostTime)
            isolator?.hear(buffer, at: .now - .seconds(age)) { continuation.yield($0) }
        }
        do { try tap.start(bundleIDs: [bundleID]) } catch { stop(); throw error }
        return stream
    }

    func stop() {
        tap.stop()
        tap.onBuffer = nil
        continuation?.finish()
        continuation = nil
    }

    /// Runs the voice isolation audio unit and turns its output into voice / no voice.
    /// Mono, one 20 ms block per decision: 4% of a core in real time, where stereo in the
    /// tap's small buffers took 11% (measured 14 Dec).
    private final class Isolator {
        private static let chunkFrames = 2  // 40 ms: 25 messages a second
        private let engine = AVAudioEngine()
        private let format: AVAudioFormat
        private let input: AVAudioPCMBuffer   // the block being filled
        private let output: AVAudioPCMBuffer
        private let effect: AVAudioUnitEffect
        private let blockLength: Int
        private var filled = 0
        private var detector = VoiceDetector()
        private var chunk: [Bool] = []
        private var chunkStart: ContinuousClock.Instant?

        init(sampleRate: Double) throws {
            format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
            blockLength = Int(sampleRate * VoiceDetector.frame)
            effect = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
                componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_AUSoundIsolation,
                componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
            input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(blockLength))!
            input.frameLength = AVAudioFrameCount(blockLength)
            output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(blockLength))!
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: AVAudioFrameCount(blockLength))
            engine.attach(effect)
            engine.connect(engine.inputNode, to: effect, format: format)
            engine.connect(effect, to: engine.mainMixerNode, format: format)
            // The "voice" model, not "high quality voice": measured 14 Dec, it mistakes
            // instruments for a voice far less (0–2% against up to 53%) and is faster.
            let parameters: [(AudioUnitParameterID, Float)] = [
                (AudioUnitParameterID(kAUSoundIsolationParam_SoundToIsolate), Float(kAUSoundIsolationSoundType_Voice)),
                (AudioUnitParameterID(kAUSoundIsolationParam_WetDryMixPercent), 100),
            ]
            for (id, value) in parameters {
                let status = AudioUnitSetParameter(effect.audioUnit, id, kAudioUnitScope_Global, 0, value, 0)
                guard status == noErr else { throw ListenerError.isolation("parameter \(id): \(status)") }
            }
            let provided = engine.inputNode.setManualRenderingInputPCMFormat(format) { [input] _ in
                UnsafePointer(input.mutableAudioBufferList)
            }
            guard provided else { throw ListenerError.isolation("input format") }
            try engine.start()
        }

        func hear(_ buffer: AVAudioPCMBuffer, at start: ContinuousClock.Instant, emit: (Chunk) -> Void) {
            guard let source = buffer.floatChannelData else { return }
            let frames = Int(buffer.frameLength), stride = buffer.stride
            let left = source[0], right = source[Int(buffer.format.channelCount) > 1 ? 1 : 0]
            var position = 0
            while position < frames {
                let length = min(blockLength - filled, frames - position)
                var half: Float = 0.5
                vDSP_vasm(left + position * stride, stride, right + position * stride, stride, &half,
                          input.floatChannelData![0] + filled, 1, vDSP_Length(length))  // (left + right) / 2
                position += length
                filled += length
                guard filled == blockLength else { return }
                filled = 0
                guard (try? engine.renderOffline(input.frameLength, to: output)) == .success else { continue }
                // The block that just ended, moved back by the isolation's delay.
                if chunk.isEmpty {
                    chunkStart = start + .seconds(Double(position) / format.sampleRate - VoiceDetector.frame
                                                  - effect.auAudioUnit.latency)
                }
                chunk.append(detector.hear(voice: level(output), mix: level(input)))
                if chunk.count == Self.chunkFrames {
                    emit(Chunk(start: chunkStart!, voiced: chunk))
                    chunk.removeAll(keepingCapacity: true)
                }
            }
        }

        /// Average level in dB.
        private func level(_ buffer: AVAudioPCMBuffer) -> Float {
            var mean: Float = 0
            vDSP_measqv(buffer.floatChannelData![0], 1, &mean, vDSP_Length(buffer.frameLength))
            return 10 * log10(max(mean, 1e-12))
        }
    }
}
