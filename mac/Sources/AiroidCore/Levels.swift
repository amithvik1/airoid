// How loud a call was, ten seconds at a time, to see afterwards where it went wrong. No sound is kept.
import Foundation

public struct Levels: Sendable {
    private var mic = 0.0, sent = 0.0, caller = 0.0
    private var micCount = 0, sentCount = 0, callerCount = 0, seconds = 0
    private var high = HighPass(), highs = 0.0, clipped = 0

    public init() {}

    public mutating func add(caller samples: [Int16]) {
        caller += Self.squares(samples)
        callerCount += samples.count
        for sample in samples {
            if sample == .max || sample == .min { clipped += 1 }
            let above = high.pass(Double(sample))
            highs += above * above
        }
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
            + "caller \(Self.db(caller, callerCount)) dB, clipped \(clipped), above 4.5 kHz \(Self.db(highs, callerCount) - Self.db(caller, callerCount)) dB"
        (highs, clipped) = (0, 0)
        (mic, sent, caller, micCount, sentCount, callerCount) = (0, 0, 0, 0, 0, 0)
        return line
    }

    private static func squares(_ samples: [Int16]) -> Double { samples.reduce(0) { $0 + Double($1) * Double($1) } }

    /// Below full scale: 0 is the loudest there is.
    private static func db(_ squares: Double, _ count: Int) -> Int {
        Int((10 * log10(max(squares / Double(max(count, 1)), 1) / (32768 * 32768))).rounded())
    }
}

/// Lets through what is above 4.5 kHz at 16 kHz. A narrowband phone call has next to nothing there
/// (-35 dB of the whole or less), a clear one a good deal more.
private struct HighPass: Sendable {
    private var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0

    mutating func pass(_ x: Double) -> Double {  // second-order Butterworth
        let w = 2 * Double.pi * 4500 / 16000, alpha = sin(w) / 2.0.squareRoot(), a = 1 + alpha
        let b = (1 + cos(w)) / 2 / a
        let y = b * (x - 2 * x1 + x2) + 2 * cos(w) / a * y1 - (1 - alpha) / a * y2
        (x1, x2, y1, y2) = (x, x1, y, y1)
        return y
    }
}
