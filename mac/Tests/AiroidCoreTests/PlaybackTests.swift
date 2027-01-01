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
