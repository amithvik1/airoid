import Foundation

/// Stops the caller hearing themselves: while their voice is coming out of the Mac, the mic is
/// turned far down. The rest of the time the mic is left exactly as it is.
/// shortcut: talking over the caller is faint, also with headphones; real echo cancelling if that
/// matters. (Apple's voice processing was tried and swallowed words.)
public struct EchoGate: Sendable {
    private var until: TimeInterval = 0
    public init() {}

    /// `samples` of the caller's voice will play after `wait` seconds of sound already queued.
    public mutating func play(_ samples: [Int16], after wait: TimeInterval, at now: TimeInterval) {
        guard !samples.isEmpty else { return }
        let power = samples.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(samples.count)
        guard power > 300 * 300 else { return }  // line noise is not talking
        // 0.3 s more for the speaker's delay and the room.
        until = max(until, now + wait + Double(samples.count) / 16000 + 0.3)
    }

    public func gain(at now: TimeInterval) -> Float { now < until ? 0.05 : 1 }
}
