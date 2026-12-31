// How loud a call was, ten seconds at a time, to see afterwards where it went wrong. No sound is kept.
import Foundation

public struct Levels: Sendable {
    private var mic = 0.0, sent = 0.0, caller = 0.0
    private var micCount = 0, sentCount = 0, callerCount = 0, seconds = 0

    public init() {}

    public mutating func add(caller samples: [Int16]) {
        caller += Self.squares(samples)
        callerCount += samples.count
    }

    /// The mic as heard and as sent on. A line comes back for every 10 seconds of it.
    public mutating func add(mic raw: [Int16], sent clean: [Int16]) -> String? {
        mic += Self.squares(raw)
        micCount += raw.count
        sent += Self.squares(clean)
        sentCount += clean.count
        guard sentCount >= 160_000 else { return nil }
        seconds += 10
        let line = "\(seconds) s: mic \(Self.db(mic, micCount)) dB, sent \(Self.db(sent, sentCount)) dB, "
            + "caller \(Self.db(caller, callerCount)) dB"
        (mic, sent, caller, micCount, sentCount, callerCount) = (0, 0, 0, 0, 0, 0)
        return line
    }

    private static func squares(_ samples: [Int16]) -> Double { samples.reduce(0) { $0 + Double($1) * Double($1) } }

    /// Below full scale: 0 is the loudest there is.
    private static func db(_ squares: Double, _ count: Int) -> Int {
        Int((10 * log10(max(squares / Double(max(count, 1)), 1) / (32768 * 32768))).rounded())
    }
}
