// The Mac's mic and speaker during a call. All sound crossing this file is 16 kHz mono.
@preconcurrency import AVFoundation
import CoreAudio
import os

/// The caller's voice waiting for the speaker.
struct Playback {
    private var waiting: [Int16] = []
    private var filling = true
    private(set) var gaps = 0, dropped = 0  // ran out while playing; samples thrown away

    mutating func add(_ samples: [Int16]) {
        // Over 300 ms already waiting: drop, or the delay only grows.
        if waiting.count < 4800 { waiting += samples } else { dropped += samples.count }
    }

    /// Exactly `count` samples, silence where there is nothing to play.
    mutating func take(_ count: Int) -> [Int16] {
        // After running dry, collect 40 ms first, so uneven arrival does not chop words up.
        if filling, waiting.count < 640 { return [Int16](repeating: 0, count: count) }
        let found = min(count, waiting.count)
        if found < count { gaps += 1 }
        let out = waiting.prefix(found) + repeatElement(0, count: count - found)
        waiting.removeFirst(found)
        filling = waiting.isEmpty
        return Array(out)
    }
}

public final class VoiceIO: @unchecked Sendable {
    private struct State {
        var playback = Playback()
        let echo = EchoCanceller()
    }

    private var microphone = AVAudioEngine()
    private var speaker = AVAudioEngine()  // apart from the microphone's, so it can change device
    private let control = DispatchQueue(label: "airoid.engines")  // for the two engines and the below
    private var observer: NSObjectProtocol?
    private var stopped = false
    private let state = OSAllocatedUnfairLock(uncheckedState: State())
    private let queue = DispatchQueue(label: "airoid.mic", qos: .userInteractive)
    private let onMic: @Sendable (_ raw: [Int16], _ clean: [Int16]) -> Void

    public var microphoneID = ""  // a particular microphone; empty follows the Mac's default

    public init(onMic: @escaping @Sendable (_ raw: [Int16], _ clean: [Int16]) -> Void) {
        self.onMic = onMic
    }

    /// How often the speaker's sound has had to be cut or filled for the echo canceller.
    public var slips: (trimmed: Int, missing: Int) { state.withLockUnchecked { ($0.echo.trimmed, $0.echo.missing) } }

    /// Breaks in the caller's voice on this Mac, and samples of it thrown away, since the call began.
    public var breaks: (gaps: Int, dropped: Int) { state.withLockUnchecked { ($0.playback.gaps, $0.playback.dropped) } }

    /// The caller's voice.
    public func receive(_ samples: [Int16]) {
        state.withLockUnchecked { $0.playback.add(samples) }
    }

    public func start() throws {
        try control.sync {
            try build()
            // Headphones plugged in or taken out: the engine stops itself, and has to be made again.
            observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil,
                                                              queue: nil) { [weak self] note in
                let changed = (note.object as? AVAudioEngine).map(ObjectIdentifier.init)
                // Not from inside the notification: letting go of its engine there can deadlock.
                self?.control.async { [weak self] in
                    guard let self, changed == ObjectIdentifier(self.microphone) || changed == ObjectIdentifier(self.speaker),
                          !self.microphone.isRunning || !self.speaker.isRunning else { return }
                    self.rebuild()
                }
            }
        }
    }

    private func rebuild() {
        guard !stopped else { return }
        microphone.stop()
        speaker.stop()
        microphone = AVAudioEngine()
        speaker = AVAudioEngine()
        // The new device may not be ready yet.
        do { try build() } catch { control.asyncAfter(deadline: .now() + 1) { [weak self] in self?.rebuild() } }
    }

    private func build() throws {
        let wire = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
        let source = AVAudioSourceNode(format: wire) { [state] _, _, frames, list in
            let samples = state.withLockUnchecked { state in
                let samples = state.playback.take(Int(frames))
                state.echo.play(samples)  // exactly what the speaker gets
                return samples
            }
            let out = UnsafeMutableAudioBufferListPointer(list)[0].mData!.assumingMemoryBound(to: Float.self)
            for (index, sample) in samples.enumerated() { out[index] = Float(sample) / 32768 }
            return noErr
        }
        let tone = Self.clearer()
        speaker.attach(source)
        speaker.attach(tone)
        speaker.connect(source, to: tone, format: wire)
        speaker.connect(tone, to: speaker.mainMixerNode, format: wire)

        // Unplugged since it was chosen: the default still works.
        if !microphoneID.isEmpty, let device = Self.device(microphoneID) {
            try? microphone.inputNode.auAudioUnit.setDeviceID(device)
        }
        let format = microphone.inputNode.outputFormat(forBus: 0)
        let mono = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: format.sampleRate, channels: 1, interleaved: false)!
        guard format.sampleRate > 0, let resample = AVAudioConverter(from: mono, to: wire) else {
            throw NSError(domain: "Airoid", code: 1, userInfo: [NSLocalizedDescriptionKey: "No microphone found."])
        }
        // A sink gets the mic every 10 ms or so; a tap only every 100 ms, which broke up the voice.
        let sink = AVAudioSinkNode { [queue, state, onMic] _, frames, list in
            let first = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))[0]
            let copy = Array(UnsafeBufferPointer(start: first.mData!.assumingMemoryBound(to: Float.self), count: Int(frames)))
            queue.async {
                let input = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: AVAudioFrameCount(copy.count))!
                input.frameLength = input.frameCapacity
                input.floatChannelData![0].update(from: copy, count: copy.count)
                let size = AVAudioFrameCount(Double(copy.count) * 16000 / mono.sampleRate) + 32
                let output = AVAudioPCMBuffer(pcmFormat: wire, frameCapacity: size)!
                nonisolated(unsafe) var next: AVAudioPCMBuffer? = input
                resample.convert(to: output, error: nil) { _, status in
                    defer { next = nil }
                    status.pointee = next == nil ? .noDataNow : .haveData
                    return next
                }
                let raw = UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength))
                    .map { Int16(max(-32768, min(32767, $0 * 32768))) }
                let clean = state.withLockUnchecked { $0.echo.clean(raw) }
                if !clean.isEmpty { onMic(raw, clean) }
            }
            return noErr
        }
        microphone.attach(sink)
        microphone.connect(microphone.inputNode, to: sink, format: format)

        try speaker.start()
        try microphone.start()
    }

    /// A phone call often carries nothing above 4 kHz and much of its weight low down, which sounds
    /// muffled: less of the boom, more of where consonants are, and room so that cannot overload.
    static func clearer() -> AVAudioUnitEQ {
        let tone = AVAudioUnitEQ(numberOfBands: 2)
        for (band, (hertz, gain)) in zip(tone.bands, [(450, -3), (2600, 6)] as [(Float, Float)]) {
            (band.filterType, band.frequency, band.bandwidth, band.gain, band.bypass) = (.parametric, hertz, 1.5, gain, false)
        }
        tone.globalGain = -3
        return tone
    }

    private static func device(_ uid: String) -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var name = uid as CFString, device = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let found = withUnsafeMutablePointer(to: &name) {
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                       UInt32(MemoryLayout<CFString>.size), $0, &size, &device)
        }
        return found == noErr && device != 0 ? device : nil
    }

    public func stop() {
        control.sync {
            stopped = true
            if let observer { NotificationCenter.default.removeObserver(observer) }
            microphone.stop()
            speaker.stop()
        }
    }
}
