import AVFoundation
import CoreAudio

/// Listens to what Spotify or Music plays, on this Mac only, through a Core Audio
/// process tap (macOS 14.4+; by bundle ID on macOS 26). The sound still plays normally.
/// macOS asks the user once ("System Audio Recording"). Nothing is stored or sent.
nonisolated final class PlayerAudioTap: @unchecked Sendable {
    enum TapError: Error { case tap(OSStatus), aggregate(OSStatus), ioProc(OSStatus), start(OSStatus), format }

    /// Called on the audio queue with each buffer and the host time it was captured.
    var onBuffer: ((AVAudioPCMBuffer, UInt64) -> Void)?
    private(set) var format: AVAudioFormat?

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "LyricsVisualizer.audio", qos: .userInitiated)

    func start(bundleIDs: [String]) throws(TapError) {
        stop()
        let description = CATapDescription(stereoMixdownOfProcesses: [])
        description.bundleIDs = bundleIDs
        description.isProcessRestoreEnabled = true  // keep working if the player restarts
        description.isPrivate = true
        description.muteBehavior = .unmuted
        description.name = "LyricsVisualizer"
        var status = AudioHardwareCreateProcessTap(description, &tapID)
        guard status == noErr else { throw .tap(status) }

        var streamFormat = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        status = AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &streamFormat)
        guard status == noErr, let format = AVAudioFormat(streamDescription: &streamFormat) else { throw .format }
        self.format = format

        var device: [String: Any] = [
            kAudioAggregateDeviceNameKey: "LyricsVisualizer Listener",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,  // sleeps until the player makes sound
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true,
                                               kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        if let output = Self.defaultOutputUID() {  // clock the device from the speakers
            device[kAudioAggregateDeviceMainSubDeviceKey] = output
            device[kAudioAggregateDeviceSubDeviceListKey] = [[kAudioSubDeviceUIDKey: output]]
        }
        status = AudioHardwareCreateAggregateDevice(device as CFDictionary, &aggregateID)
        guard status == noErr else { throw .aggregate(status) }

        status = AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, queue) { [weak self] _, input, inputTime, _, _ in
            guard let self, let format = self.format else { return }
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: input, deallocator: nil) else { return }
            self.onBuffer?(buffer, inputTime.pointee.mHostTime)
        }
        guard status == noErr else { throw .ioProc(status) }
        status = AudioDeviceStart(aggregateID, procID)
        guard status == noErr else { throw .start(status) }
    }

    func stop() {
        if aggregateID != kAudioObjectUnknown {
            AudioDeviceStop(aggregateID, procID)
            if let procID { AudioDeviceDestroyIOProcID(aggregateID, procID) }
            AudioHardwareDestroyAggregateDevice(aggregateID)
            queue.sync {}  // let a callback that is still running finish
        }
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        procID = nil
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    deinit { stop() }

    private static func defaultOutputUID() -> String? {
        var deviceID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID) == noErr
        else { return nil }
        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        address.mSelector = kAudioDevicePropertyDeviceUID
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &uid) == noErr else { return nil }
        return uid?.takeRetainedValue() as String?
    }
}
