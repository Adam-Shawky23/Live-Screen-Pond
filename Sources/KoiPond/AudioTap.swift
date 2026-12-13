import AudioToolbox
import CoreAudio
import Foundation
import KoiCore
import QuartzCore

/// Listens to the Mac's sound output while the fish dance and reports bass hits.
/// Sound is checked in memory and thrown away. Without permission macOS sends silence, so no hits arrive.
final class AudioTap {
    var onHit: ((Double, Float) -> Void)?
    /// Voice loudness from 0 to 1 and when it was heard. Read on the main thread.
    private(set) var voice: (level: Float, time: Double) = (0, 0)
    private let queue = DispatchQueue(label: "koipond.audio", qos: .userInitiated)
    private var tap = AudioObjectID(kAudioObjectUnknown), device = AudioObjectID(kAudioObjectUnknown)
    private var proc: AudioDeviceIOProcID?
    private var wanted = false

    init() {
        // Switching between speakers and headphones needs a fresh start.
        var a = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, queue) { [weak self] _, _ in
            guard let self, self.wanted else { return }
            self.close(); self.open()
        }
    }

    func start() { queue.async { if !self.wanted { self.wanted = true; self.open() } } }
    func stop() { queue.async { if self.wanted { self.wanted = false; self.close() } } }

    private static func address(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private func open() {
        let d = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        d.name = "Koi Pond"; d.isPrivate = true; d.muteBehavior = .unmuted
        guard check("create tap", AudioHardwareCreateProcessTap(d, &tap)) else { return close() }

        var format = AudioStreamBasicDescription(), size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var a = Self.address(kAudioTapPropertyFormat)
        guard check("read format", AudioObjectGetPropertyData(tap, &a, 0, nil, &size, &format)), format.mSampleRate > 0 else { return close() }

        var output = AudioObjectID(), outSize = UInt32(MemoryLayout<AudioObjectID>.size)
        a = Self.address(kAudioHardwarePropertyDefaultSystemOutputDevice)
        guard check("find output", AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &outSize, &output)) else { return close() }
        var uid: Unmanaged<CFString>?, uidSize = UInt32(MemoryLayout<CFString?>.size)
        a = Self.address(kAudioDevicePropertyDeviceUID)
        guard check("read output name", AudioObjectGetPropertyData(output, &a, 0, nil, &uidSize, &uid)), let out = uid?.takeRetainedValue() else { return close() }

        let setup: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Koi Pond", kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: out, kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false, kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: out]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: d.uuid.uuidString]],
        ]
        guard check("create device", AudioHardwareCreateAggregateDevice(setup as CFDictionary, &device)) else { return close() }

        let meter = VoiceMeter(sampleRate: format.mSampleRate)
        let detector = BeatDetector(sampleRate: format.mSampleRate), channels = max(1, Int(format.mChannelsPerFrame))
        let status = AudioDeviceCreateIOProcIDWithBlock(&proc, device, queue) { [weak self] _, input, _, _, _ in
            let now = CACurrentMediaTime()
            // The tap is the last input; a microphone on the same device would come before it.
            guard let b = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input)).last, let p = b.mData else { return }
            let x = p.assumingMemoryBound(to: Float.self), n = Int(b.mDataByteSize) / 4
            let samples = stride(from: 0, to: n, by: channels).map { x[$0] }
            meter.process(samples)
            let hits = detector.process(samples), level = meter.level
            DispatchQueue.main.async {
                guard let self else { return }
                if level > 0.01 { self.voice = (level, now) } else { self.voice.level = 0 }
                for h in hits { self.onHit?(now, h.strength) }
            }
        }
        guard check("create reader", status), check("start", AudioDeviceStart(device, proc)) else { return close() }
    }

    private func close() {
        if device != kAudioObjectUnknown {
            if let proc { AudioDeviceStop(device, proc); AudioDeviceDestroyIOProcID(device, proc) }
            AudioHardwareDestroyAggregateDevice(device)
        }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        proc = nil; device = AudioObjectID(kAudioObjectUnknown); tap = AudioObjectID(kAudioObjectUnknown)
    }

    private func check(_ what: String, _ s: OSStatus) -> Bool {
        if s != noErr { NSLog("Beat listening unavailable (\(what): \(s)); dancing at a fixed speed") }
        return s == noErr
    }
}
