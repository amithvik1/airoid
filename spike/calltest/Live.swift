// Throwaway: Mac mic -> phone call, phone call -> Mac speaker, for 30 seconds.
import AVFoundation

func toFloat(_ s: Int16) -> Float { Float(s) / 32768 }
func toInt16(_ f: Float) -> Int16 { Int16(max(-32768, min(32767, f * 32768))) }

@main struct Live {
    static func main() async throws {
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
            try? toPhone.fileHandleForWriting.write(contentsOf: data)
        }

        var rest = Data()
        fromPhone.fileHandleForReading.readabilityHandler = { handle in
            rest += handle.availableData
            let count = rest.count / 2
            guard count > 0 else { return }
            let buffer = AVAudioPCMBuffer(pcmFormat: wire, frameCapacity: AVAudioFrameCount(count))!
            buffer.frameLength = AVAudioFrameCount(count)
            rest.withUnsafeBytes { raw in
                for i in 0..<count { buffer.floatChannelData![0][i] = toFloat(raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self)) }
            }
            rest = Data(rest.dropFirst(count * 2))
            player.scheduleBuffer(buffer)
        }

        try adb.run()
        try engine.start()
        player.play()
        print("LIVE for 30 seconds. Talk into the Mac, listen on the other phone.")
        for _ in 0..<30 where adb.isRunning { try await Task.sleep(for: .seconds(1)) }
        engine.stop()
        try? toPhone.fileHandleForWriting.close()
        // The phone restores its mic 5 seconds after the sound stops.
        for _ in 0..<8 where adb.isRunning { try await Task.sleep(for: .seconds(1)) }
        if adb.isRunning { adb.terminate() }
        print("Done. Loudest Mac mic level: \(Int(peak * 100))%\(peak == 0 ? " (silent: check microphone permission)" : "")")
    }
}
