// Throwaway: Mac mic -> phone call, phone call -> Mac speaker, for 30 seconds.
import AVFoundation
import os

func toFloat(_ s: Int16) -> Float { Float(s) / 32768 }
func toInt16(_ f: Float) -> Int16 { Int16(max(-32768, min(32767, f * 32768))) }

@main struct Live {
    static func main() async throws {
        setbuf(stdout, nil) // or "talk now" only shows after the run
        precondition(toInt16(toFloat(-32768)) == -32768 && toInt16(toFloat(1234)) == 1234 && toInt16(2) == 32767)
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            print("Microphone denied: allow it for your terminal in System Settings > Privacy & Security."); exit(1)
        }
        let adb = Process(), toPhone = Pipe(), fromPhone = Pipe()
        adb.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        adb.arguments = ["adb", "shell", "-T", "CLASSPATH=/data/local/tmp/airoid-calltest.jar", "app_process", "/", "CallTest", "live"]
        adb.standardInput = toPhone
        adb.standardOutput = fromPhone
        signal(SIGPIPE, SIG_IGN)

        let engine = AVAudioEngine(), player = AVAudioPlayerNode()
        let wire = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: wire)
        let mic = engine.inputNode.outputFormat(forBus: 0)
        let resample = AVAudioConverter(from: mic, to: wire)!
        var peak: Float = 0
        let ready = OSAllocatedUnfairLock(initialState: false) // the phone helper has started
        let queued = OSAllocatedUnfairLock(initialState: 0)    // samples waiting to be played
        let began = Date()
        engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: mic) { buffer, _ in
            let out = AVAudioPCMBuffer(pcmFormat: wire, frameCapacity: AVAudioFrameCount(Double(buffer.frameLength) * 16000 / mic.sampleRate) + 32)!
            var given = false
            resample.convert(to: out, error: nil) { _, status in
                status.pointee = given ? .noDataNow : .haveData
                defer { given = true }
                return given ? nil : buffer
            }
            let samples = UnsafeBufferPointer(start: out.floatChannelData![0], count: Int(out.frameLength))
            peak = max(peak, samples.map(abs).max() ?? 0)
            let data = samples.map(toInt16).withUnsafeBufferPointer { Data(buffer: $0) }
            // Sound sent before the helper reads would queue up and stay as delay.
            if ready.withLock({ $0 }) { try? toPhone.fileHandleForWriting.write(contentsOf: data) }
        }

        var rest = Data(), started = false
        fromPhone.fileHandleForReading.readabilityHandler = { handle in
            rest += handle.availableData
            if !rest.isEmpty, !started {
                started = true
                ready.withLock { $0 = true }
                print(String(format: "Phone ready after %.1f s: talk now.", Date().timeIntervalSince(began)))
            }
            let count = rest.count / 2
            guard count > 0 else { return }
            let buffer = AVAudioPCMBuffer(pcmFormat: wire, frameCapacity: AVAudioFrameCount(count))!
            buffer.frameLength = AVAudioFrameCount(count)
            rest.withUnsafeBytes { raw in
                for i in 0..<count { buffer.floatChannelData![0][i] = toFloat(raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self)) }
            }
            rest = Data(rest.dropFirst(count * 2))
            // Over 300 ms already waiting: drop, or the delay only grows.
            guard queued.withLock({ $0 }) < 4800 else { return }
            queued.withLock { $0 += count }
            player.scheduleBuffer(buffer) { queued.withLock { $0 -= count } }
        }

        try adb.run()
        try engine.start()
        player.play()
        print("LIVE for 30 seconds.")
        for _ in 0..<30 where adb.isRunning { try await Task.sleep(for: .seconds(1)) }
        engine.stop()
        ready.withLock { $0 = false } // stop sending; the helper ends itself 5 s later
        // The phone restores its mic 5 seconds after the sound stops.
        for _ in 0..<8 where adb.isRunning { try await Task.sleep(for: .seconds(1)) }
        if adb.isRunning { adb.terminate() }
        print("Done. Loudest Mac mic level: \(Int(peak * 100))%\(peak == 0 ? " (silent: check microphone permission)" : "")")
    }
}
