// The call's voice: Mac microphone to the caller, caller to the Mac speaker, through a helper
// that runs on the phone as the adb shell user (spike/calltest/CallTest.java).
import AiroidCore
@preconcurrency import AVFoundation
import CoreAudio
import os

final class CallAudio: @unchecked Sendable {  // all state lives on `queue`
    // Shared by all calls: a new helper starts only once the last one has given the phone its sound back.
    private static let shared = DispatchQueue(label: "airoid.audio")
    private var queue: DispatchQueue { Self.shared }
    private let over = OSAllocatedUnfairLock(initialState: false)  // nothing more to say about the phone's mic
    private let model: String
    private let onProblem: @Sendable (String) -> Void
    private let onLive: @Sendable (Bool) -> Void  // sound is flowing through the Mac
    private var voice: VoiceIO?
    private var micVolume: (device: AudioDeviceID, volume: Float32)?  // to give back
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

    /// `onLive`, which after the first `false` is never called again: a helper winding down must
    /// not touch the mic of the call sound that replaced it.
    private func live(_ on: Bool) {
        over.withLock { over in
            guard !over else { return }
            over = !on
            onLive(on)
        }
    }

    /// A quiet mic setting makes the user faint for the caller: raised for the call, then put back.
    private func raiseMicVolume() {
        var address = property(kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeInput)
        var volume = Float32(0), size = UInt32(MemoryLayout<Float32>.size)
        guard let device = defaultDevice(kAudioHardwarePropertyDefaultInputDevice),
              AudioObjectGetPropertyData(device, &address, 0, nil, &size, &volume) == noErr, volume < 0.75 else { return }
        var wanted = Float32(0.75)
        if AudioObjectSetPropertyData(device, &address, 0, nil, size, &wanted) == noErr { micVolume = (device, volume) }
    }

    private func micSetting() -> String {
        var address = property(kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeInput)
        var volume = Float32(0), size = UInt32(MemoryLayout<Float32>.size)
        guard let device = defaultDevice(kAudioHardwarePropertyDefaultInputDevice),
              AudioObjectGetPropertyData(device, &address, 0, nil, &size, &volume) == noErr else { return "?" }
        return String(format: "%.2f", volume)
    }

    private func restoreMicVolume() {
        guard var (device, volume) = micVolume else { return }
        var address = property(kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeInput)
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &volume)
        micVolume = nil
    }

    /// The helper ends by itself once its input closes, and gives the phone its sound back.
    func stop() {
        live(false)
        queue.async {
            self.stopped = true
            self.voice?.stop()
            self.restoreMicVolume()
            try? self.input?.close()
            if let process = self.process {
                DispatchQueue.global().asyncAfter(deadline: .now() + 5) { if process.isRunning { process.terminate() } }
                process.waitUntilExit()  // holds back the next call's helper, which shares this queue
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
        guard let adb = adbPath() else {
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
        process.arguments = ["-s", serial, "shell", "-T",
                             // Ignored, a dropped adb link ends the helper by closing its input, and it restores the volume.
                             "trap '' HUP;", "export", "CLASSPATH=\(remote);", "exec", "app_process", "/", "CallTest", "live"]
        process.standardInput = toPhone
        process.standardOutput = fromPhone
        process.standardError = messages
        signal(SIGPIPE, SIG_IGN)

        let ready = OSAllocatedUnfairLock(initialState: false)  // the helper has started
        let rest = OSAllocatedUnfairLock(initialState: Data())
        let speaker = toPhone.fileHandleForWriting
        let muted = muted
        // How loud each ten seconds were, for calls that turn bad part way. Kept across calls.
        let history = URL.applicationSupportDirectory.appending(path: "Airoid/levels.log")
        if (try? history.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 > 200_000
            || !FileManager.default.fileExists(atPath: history.path) {
            FileManager.default.createFile(atPath: history.path, contents: nil)
        }
        let record = try? FileHandle(forWritingTo: history)
        _ = try? record?.seekToEnd()
        try? record?.write(contentsOf: Data("call at \(Date().formatted())\n".utf8))
        let levels = OSAllocatedUnfairLock(initialState: Levels())
        let voice = VoiceIO { [weak self] raw, clean in
            // Sound sent before the helper reads would queue up and stay as delay.
            guard ready.withLock({ $0 }) else { return }
            let silent = muted.withLock { $0 }
            let samples = silent ? [Int16](repeating: 0, count: clean.count) : clean
            try? speaker.write(contentsOf: samples.withUnsafeBufferPointer { Data(buffer: $0) })
            guard let line = levels.withLock({ $0.add(mic: raw, sent: samples) }) else { return }
            self?.queue.async {
                guard let self, let slips = self.voice?.slips, let breaks = self.voice?.breaks else { return }
                let note = "\(line), mic setting \(self.micSetting()), speaker cut \(slips.trimmed), filled \(slips.missing), "
                    + "playback gaps \(breaks.gaps), dropped \(breaks.dropped)\n"
                try? record?.write(contentsOf: Data(note.utf8))
            }
        }
        fromPhone.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { return handle.readabilityHandler = nil }
            if !ready.withLock({ was in defer { was = true }; return was }) { self?.live(true) }
            let samples = rest.withLock { rest -> [Int16] in
                rest += data
                let count = rest.count / 2
                let samples = rest.withUnsafeBytes { raw in (0..<count).map { raw.loadUnaligned(fromByteOffset: $0 * 2, as: Int16.self) } }
                rest = Data(rest.dropFirst(count * 2))
                return samples
            }
            levels.withLock { $0.add(caller: samples) }
            voice.receive(samples)
        }
        // What the phone helper reports, kept for the last call: the place to look when it sounds wrong.
        let log = URL.applicationSupportDirectory.appending(path: "Airoid/call.log")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let notes = try? FileHandle(forWritingTo: log)
        messages.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { return handle.readabilityHandler = nil }
            try? notes?.write(contentsOf: data)
        }
        process.terminationHandler = { [queue, weak self] _ in
            self?.live(false)
            queue.async { [weak self] in
                guard let self, !stopped else { return }
                stop()  // nothing is sent any more: the Mac's mic must not stay open
                onProblem("Call sound stopped. It stays on the phone.")
            }
        }

        try process.run()
        self.process = process
        input = speaker
        voice.microphoneID = UserDefaults.standard.string(forKey: "microphone") ?? ""
        if voice.microphoneID.isEmpty { raiseMicVolume() }
        try voice.start()
        self.voice = voice
    }

    private func defaultDevice(_ selector: AudioObjectPropertySelector) -> AudioDeviceID? {
        var address = property(selector)
        var device = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr ? device : nil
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
