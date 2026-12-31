// The call's voice: Mac microphone to the caller, caller to the Mac speaker, through a helper
// that runs on the phone as the adb shell user (spike/calltest/CallTest.java).
import AiroidCore
@preconcurrency import AVFoundation
import CoreAudio
import os

private func toFloat(_ sample: Int16) -> Float { Float(sample) / 32768 }
private func toInt16(_ sample: Float) -> Int16 { Int16(max(-32768, min(32767, sample * 32768))) }

final class CallAudio: @unchecked Sendable {  // all state lives on `queue`
    private let queue = DispatchQueue(label: "airoid.audio")
    private let model: String
    private let onProblem: @Sendable (String) -> Void
    private let onLive: @Sendable (Bool) -> Void  // sound is flowing through the Mac
    private var engine: AVAudioEngine?  // mic and speaker together, so the echo can be cancelled
    private var player: AVAudioPlayerNode?
    private var onSpeaker = false
    private let muted = OSAllocatedUnfairLock(initialState: false)
    private var process: Process?
    private var input: FileHandle?
    private var stopped = false

    init(model: String, onLive: @escaping @Sendable (Bool) -> Void,
         onProblem: @escaping @Sendable (String) -> Void) {
        self.onLive = onLive
        self.model = model
        self.onProblem = onProblem
    }

    func start() {
        queue.async {
            do { try self.run() } catch { self.onProblem(error.localizedDescription) }
        }
    }

    func setMuted(_ on: Bool) { muted.withLock { $0 = on } }

    /// On: the Mac's own speakers, even with headphones connected. Off: the system's output.
    func setSpeaker(_ on: Bool) {
        queue.async {
            self.onSpeaker = on
            self.route()
        }
    }

    private func route() {
        guard let engine, let player, let device = onSpeaker ? builtInSpeaker() : defaultOutput() else { return }
        player.stop()
        engine.stop()
        do {
            try engine.outputNode.auAudioUnit.setDeviceID(device)
            try engine.start()
            player.play()
        } catch {
            onProblem("Could not change the speaker: \(error.localizedDescription)")
        }
    }

    /// The helper ends by itself once its input closes, and gives the phone its sound back.
    func stop() {
        queue.async {
            self.stopped = true
            self.engine?.stop()
            try? self.input?.close()
            if let process = self.process {
                self.queue.asyncAfter(deadline: .now() + 10) { if process.isRunning { process.terminate() } }
            }
        }
    }

    private struct Problem: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    private func run() throws {
        if stopped { return }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw Problem("Allow Airoid to use the microphone in System Settings.")
        }
        let paths = [URL.homeDirectory.appending(path: "Library/Android/sdk/platform-tools/adb").path,
                     "/opt/homebrew/bin/adb", "/usr/local/bin/adb"]
        guard let adb = paths.first(where: FileManager.default.isExecutableFile) else {
            throw Problem("Install adb to hear calls on this Mac.")
        }
        guard let serial = adbSerial(in: try run(adb, ["devices", "-l"]), model: model) else {
            throw Problem("Connect the phone with USB or wireless debugging.")
        }
        guard let jar = Bundle.main.url(forResource: "calltest", withExtension: "jar") else {
            throw Problem("The phone helper is missing from the app.")
        }
        // Lets the app mute the phone's mic. Android looks at this when a call starts.
        _ = try? run(adb, ["-s", serial, "shell", "appops", "set", "dev.airoid.app", "MANAGE_ONGOING_CALLS", "allow"])
        let remote = "/data/local/tmp/airoid-calltest.jar"
        _ = try run(adb, ["-s", serial, "push", jar.path, remote])

        let process = Process(), toPhone = Pipe(), fromPhone = Pipe(), messages = Pipe()
        process.executableURL = URL(fileURLWithPath: adb)
        process.arguments = ["-s", serial, "shell", "-T", "CLASSPATH=\(remote)", "app_process", "/", "CallTest", "live"]
        process.standardInput = toPhone
        process.standardOutput = fromPhone
        process.standardError = messages
        signal(SIGPIPE, SIG_IGN)

        let engine = AVAudioEngine(), player = AVAudioPlayerNode()
        // Apple's echo cancelling and level control, or the caller hears themselves from our speaker.
        try engine.inputNode.setVoiceProcessingEnabled(true)
        engine.inputNode.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)
        let wire = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: wire)
        let mic = engine.inputNode.outputFormat(forBus: 0)
        // With voice processing the mic has several channels; the cleaned voice is the first.
        guard mic.sampleRate > 0,
              let voice = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: mic.sampleRate, channels: 1, interleaved: false),
              let resample = AVAudioConverter(from: voice, to: wire) else { throw Problem("No microphone found.") }
        // Without a mono output voice processing does not start.
        engine.connect(engine.mainMixerNode, to: engine.outputNode, format: voice)

        let ready = OSAllocatedUnfairLock(initialState: false)  // the helper has started
        let queued = OSAllocatedUnfairLock(initialState: 0)     // samples waiting to be played
        let rest = OSAllocatedUnfairLock(initialState: Data())
        let speaker = toPhone.fileHandleForWriting
        let muted = muted
        engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: mic) { buffer, _ in
            // Sound sent before the helper reads would queue up and stay as delay.
            guard ready.withLock({ $0 }) else { return }
            let size = AVAudioFrameCount(Double(buffer.frameLength) * 16000 / mic.sampleRate) + 32
            let out = AVAudioPCMBuffer(pcmFormat: wire, frameCapacity: size)!
            let first = AVAudioPCMBuffer(pcmFormat: voice, frameCapacity: buffer.frameLength)!
            first.frameLength = buffer.frameLength
            first.floatChannelData![0].update(from: buffer.floatChannelData![0], count: Int(buffer.frameLength))
            nonisolated(unsafe) var next: AVAudioPCMBuffer? = first
            resample.convert(to: out, error: nil) { _, status in
                defer { next = nil }
                status.pointee = next == nil ? .noDataNow : .haveData
                return next
            }
            let samples = UnsafeBufferPointer(start: out.floatChannelData![0], count: Int(out.frameLength))
            try? speaker.write(contentsOf: samples.map(muted.withLock({ $0 }) ? { _ in 0 } : toInt16).withUnsafeBufferPointer { Data(buffer: $0) })
        }
        let onLive = onLive
        fromPhone.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { return handle.readabilityHandler = nil }
            if !ready.withLock({ was in defer { was = true }; return was }) { onLive(true) }
            let samples = rest.withLock { rest -> [Int16] in
                rest += data
                let count = rest.count / 2
                let samples = rest.withUnsafeBytes { raw in (0..<count).map { raw.loadUnaligned(fromByteOffset: $0 * 2, as: Int16.self) } }
                rest = Data(rest.dropFirst(count * 2))
                return samples
            }
            // Over 300 ms already waiting: drop, or the delay only grows.
            guard !samples.isEmpty, queued.withLock({ $0 }) < 4800 else { return }
            let buffer = AVAudioPCMBuffer(pcmFormat: wire, frameCapacity: AVAudioFrameCount(samples.count))!
            buffer.frameLength = buffer.frameCapacity
            for (index, sample) in samples.enumerated() { buffer.floatChannelData![0][index] = toFloat(sample) }
            queued.withLock { $0 += samples.count }
            player.scheduleBuffer(buffer) { queued.withLock { $0 -= samples.count } }
        }
        messages.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { return handle.readabilityHandler = nil }
            NSLog("Airoid helper: %@", String(decoding: data, as: UTF8.self))
        }
        process.terminationHandler = { [queue, onLive, weak self] _ in
            onLive(false)
            queue.async { [weak self] in
                if self?.stopped == false { self?.onProblem("Call sound stopped. It stays on the phone.") }
            }
        }

        try process.run()
        self.process = process
        input = speaker
        try engine.start()
        player.play()
        self.engine = engine
        self.player = player
        if onSpeaker { route() }
    }

    private func defaultOutput() -> AudioDeviceID? {
        var address = property(kAudioHardwarePropertyDefaultOutputDevice)
        var device = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr ? device : nil
    }

    private func builtInSpeaker() -> AudioDeviceID? {
        var address = property(kAudioHardwarePropertyDevices)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return nil }
        var devices = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &devices) == noErr else { return nil }
        return devices.first { device in
            var transport = property(kAudioDevicePropertyTransportType)
            var kind = UInt32(0), length = UInt32(MemoryLayout<UInt32>.size)
            var streams = property(kAudioDevicePropertyStreams, scope: kAudioDevicePropertyScopeOutput)
            var bytes = UInt32(0)
            return AudioObjectGetPropertyData(device, &transport, 0, nil, &length, &kind) == noErr
                && kind == kAudioDeviceTransportTypeBuiltIn
                && AudioObjectGetPropertyDataSize(device, &streams, 0, nil, &bytes) == noErr && bytes > 0
        }
    }

    private func property(_ selector: AudioObjectPropertySelector,
                          scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private func run(_ tool: String, _ arguments: [String]) throws -> String {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Problem("adb could not reach the phone.") }
        return String(decoding: data, as: UTF8.self)
    }
}
