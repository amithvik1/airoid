import AVFoundation
import Testing
@testable import AiroidCore

@Test func playbackRidesOutUnevenArrival() {
    var playback = Playback()
    playback.add([Int16](repeating: 1, count: 320))
    #expect(playback.take(160) == [Int16](repeating: 0, count: 160))  // 20 ms is not enough to start
    playback.add([Int16](repeating: 1, count: 320))
    #expect(playback.take(160) == [Int16](repeating: 1, count: 160))
    #expect(playback.take(640).filter { $0 == 1 }.count == 480)  // the rest, then silence
    playback.add([2])
    #expect(playback.take(1) == [0])  // ran dry: collects again
}

@Test func playbackDoesNotFallBehind() {
    var playback = Playback()
    for _ in 0..<20 { playback.add([Int16](repeating: 1, count: 480)) }
    #expect(playback.take(20000).filter { $0 == 1 }.count == 4800)
    #expect(playback.dropped == 20 * 480 - 4800)
    #expect(playback.gaps == 1)  // asked for more than had arrived
}

// Offline, so no speaker is used.
@Test func theCallersVoiceIsMadeClearer() throws {
    func gain(_ hertz: Double) throws -> Double {
        let engine = AVAudioEngine(), tone = VoiceIO.clearer()
        let format = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
        var at = 0
        let source = AVAudioSourceNode(format: format) { _, _, frames, list in
            let out = UnsafeMutableAudioBufferListPointer(list)[0].mData!.assumingMemoryBound(to: Float.self)
            for index in 0..<Int(frames) { out[index] = Float(0.25 * sin(2 * .pi * hertz * Double(at) / 16000)); at += 1 }
            return noErr
        }
        engine.attach(source)
        engine.attach(tone)
        engine.connect(source, to: tone, format: format)
        engine.connect(tone, to: engine.mainMixerNode, format: format)
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
        try engine.start()
        defer { engine.stop() }
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096)!
        var squares = 0.0
        for _ in 0..<4 {  // the last block, once the filters have settled
            _ = try engine.renderOffline(4096, to: buffer)
            squares = (0..<Int(buffer.frameLength)).reduce(0) { $0 + Double(buffer.floatChannelData![0][$1] * buffer.floatChannelData![0][$1]) }
        }
        return 10 * log10(squares / Double(buffer.frameLength) / (0.25 * 0.25 / 2))
    }
    let low = try gain(450), high = try gain(2600)
    #expect(high - low > 6)
    #expect(high < 4 && low > -9)
}
