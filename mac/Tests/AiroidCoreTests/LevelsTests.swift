import Foundation
import Testing
@testable import AiroidCore

@Test func aLineComesEveryTenSeconds() {
    var levels = Levels()
    let half = [Int16](repeating: 16384, count: 80_000)  // 5 s at half of full scale: -6 dB
    levels.add(caller: half)
    #expect(levels.add(mic: half, sent: half) == nil)
    #expect(levels.add(mic: half, sent: half) == "10 s: mic -6 dB, sent -6 dB, caller -6 dB, clipped 0, above 4.5 kHz -57 dB")  // a flat signal: nothing that high
}

// What tells a narrowband or overloaded call from a fault in the Mac's playback.
@Test func theCallersSoundIsDescribed() {
    func line(_ caller: [Int16]) -> String {
        var levels = Levels()
        levels.add(caller: caller)
        let quiet = [Int16](repeating: 0, count: 160_000)
        return levels.add(mic: quiet, sent: quiet) ?? ""
    }
    func tone(_ hertz: Double) -> [Int16] { (0..<16_000).map { Int16(8000 * sin(2 * .pi * hertz * Double($0) / 16_000)) } }
    func highs(_ line: String) -> Int { Int(line.split(separator: " ").dropLast().last ?? "") ?? 0 }
    #expect(highs(line(tone(1_000))) < -20)
    #expect(highs(line(tone(6_500))) > -3)
    #expect(line([32767, -32768, 100]).contains("clipped 2,"))
}
