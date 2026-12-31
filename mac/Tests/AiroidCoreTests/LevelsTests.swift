import Testing
@testable import AiroidCore

@Test func aLineComesEveryTenSeconds() {
    var levels = Levels()
    let half = [Int16](repeating: 16384, count: 80_000)  // 5 s at half of full scale: -6 dB
    levels.add(caller: half)
    #expect(levels.add(mic: half, sent: half) == nil)
    #expect(levels.add(mic: half, sent: half) == "10 s: mic -6 dB, sent -6 dB, caller -6 dB")
}
