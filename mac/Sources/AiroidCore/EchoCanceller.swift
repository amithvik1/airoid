import CSpeex

/// Stops the caller hearing themselves: what the Mac plays is subtracted from what its mic hears.
/// The user's own voice keeps its level. All sound is 16 kHz mono.
public final class EchoCanceller {  // not thread safe
    private static let frame = 160  // 10 ms
    private let echo = speex_echo_state_init(160, 4096)!  // covers 256 ms of speaker delay and room
    private let cleanup = speex_preprocess_state_init(160, 16000)!
    private var played: [Int16] = [], mic: [Int16] = []
    private var callerTalked = 0  // 10 ms pieces since, counting down
    private var gain: Float = 1
    private var before: Float = 0  // mic power one piece ago: the cleanup is that far behind

    public init() {
        var rate: Int32 = 16000, noise: Int32 = 0, quiet: Int32 = -60, talking: Int32 = -30  // dB
        speex_echo_ctl(echo, SPEEX_ECHO_SET_SAMPLING_RATE, &rate)
        // Removes what the subtraction leaves, such as the speaker's distortion. The "noise filter"
        // must stay on for that (off skips the whole stage), so it is set to remove no noise.
        speex_preprocess_ctl(cleanup, SPEEX_PREPROCESS_SET_NOISE_SUPPRESS, &noise)
        speex_preprocess_ctl(cleanup, SPEEX_PREPROCESS_SET_ECHO_SUPPRESS, &quiet)
        speex_preprocess_ctl(cleanup, SPEEX_PREPROCESS_SET_ECHO_SUPPRESS_ACTIVE, &talking)
        speex_preprocess_ctl(cleanup, SPEEX_PREPROCESS_SET_ECHO_STATE, UnsafeMutableRawPointer(echo))
    }

    deinit {
        speex_preprocess_state_destroy(cleanup)
        speex_echo_state_destroy(echo)
    }

    /// Sound on its way to the speaker.
    public func play(_ samples: [Int16]) {
        played += samples
        // Older than the filter reaches would never match: keep at most 100 ms.
        if played.count > 1600 { played.removeFirst(played.count - 1600) }
    }

    /// Mic sound in, the same without the speaker's sound out, in whole 10 ms pieces.
    public func clean(_ samples: [Int16]) -> [Int16] {
        mic += samples
        var out: [Int16] = []
        while mic.count >= Self.frame {
            var near = Array(mic.prefix(Self.frame))
            mic.removeFirst(Self.frame)
            var far = Array(played.prefix(Self.frame))
            played.removeFirst(far.count)
            far += repeatElement(0, count: Self.frame - far.count)
            var result = [Int16](repeating: 0, count: Self.frame)
            speex_echo_cancellation(echo, &near, &far, &result)
            speex_preprocess_run(cleanup, &result)
            out += quieten(result, mic: near, caller: far)
        }
        return out
    }

    /// Turns a piece down further when nearly all of it (12 dB) was the speaker's sound. The steps above
    /// leave the user's voice in, so a piece with them in it loses little and is not touched.
    /// shortcut: very soft speech while the caller talks can be turned down; raise 16 if it is.
    private func quieten(_ clean: [Int16], mic: [Int16], caller: [Int16]) -> [Int16] {
        func power(_ samples: [Int16]) -> Float { samples.reduce(0) { $0 + Float($1) * Float($1) } / Float(samples.count) }
        callerTalked = power(caller) > 100 * 100 ? 30 : max(callerTalked - 1, 0)
        let onlyEcho = callerTalked > 0 && power(clean) * 16 < before
        before = power(mic)
        // Down over a few pieces, back up at once, so the start of a word is not lost.
        let next: Float = onlyEcho ? max(gain * 0.6, 0.15) : 1
        let step = (next - gain) / Float(clean.count)
        let out = clean.enumerated().map { Int16(Float($1) * (gain + step * Float($0 + 1))) }
        gain = next
        return out
    }
}
