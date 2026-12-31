import Testing
@testable import AiroidCore

private struct Noise {  // repeatable, so the test cannot flake
    var seed: UInt64
    mutating func block(_ level: Float) -> [Int16] {
        (0..<160).map { _ in
            seed = seed &* 6364136223846793005 &+ 1
            return Int16((Float(seed >> 48) / 32768 - 1) * level)
        }
    }
}

private func power(_ samples: [Int16]) -> Double {
    samples.reduce(0) { $0 + Double($1) * Double($1) } / Double(max(samples.count, 1))
}

/// Ten seconds of talk in 10 ms pieces; the speaker reaches the mic 30 ms later, a third as loud.
private func run(user: Float, caller: Float, distortion: Bool = false) -> (voice: [Int16], out: [Int16], echo: [Int16]) {
    let canceller = EchoCanceller()
    var far = Noise(seed: 1), near = Noise(seed: 2)
    var room = [Int16](repeating: 0, count: 480)
    var voice: [Int16] = [], out: [Int16] = [], echo: [Int16] = []
    for i in 0..<1000 {
        // Both talk in bursts, as people do: a constant hiss would count as room noise.
        let played = far.block(i % 80 < 50 ? caller : 0), own = near.block(i % 110 < 60 ? user : 0)
        canceller.play(played)
        // A real speaker overloads at loud moments, adding sound that was never in the signal.
        room += played.map { (distortion ? max(-5000, min(5000, $0)) : $0) / 3 }
        let heard = Array(room.prefix(160))
        room.removeFirst(160)
        out += canceller.clean(zip(own, heard).map { $0 &+ $1 })
        voice += own
        echo += heard
    }
    let tail = 3 * 16000  // after it has learnt the room
    return (voice.suffix(tail), out.suffix(tail), echo.suffix(tail))
}

@Test func removesTheSpeakersSound() {
    let result = run(user: 0, caller: 8000)
    #expect(power(result.out) < power(result.echo) / 100)  // 20 dB down
}

@Test func leavesTheUsersVoiceAlone() {
    let result = run(user: 6000, caller: 0)
    #expect(abs(power(result.out) / power(result.voice) - 1) < 0.2)
}

@Test func keepsTheUsersVoiceWhileTheCallerTalks() {
    let result = run(user: 6000, caller: 8000)
    #expect(power(result.out) > power(result.voice) * 0.5)  // within 3 dB
}

@Test func removesTheDistortedLeftover() {
    let result = run(user: 0, caller: 8000, distortion: true)
    #expect(power(result.out) < power(result.echo) / 1000)  // 30 dB down
}
