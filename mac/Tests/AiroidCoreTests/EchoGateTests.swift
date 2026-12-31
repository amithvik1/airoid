import Testing
@testable import AiroidCore

@Test func micIsTurnedDownOnlyWhileTheCallerTalks() {
    var gate = EchoGate()
    gate.play(Array(repeating: 50, count: 1600), after: 0, at: 10)  // line noise
    #expect(gate.gain(at: 10) == 1)
    gate.play(Array(repeating: 3000, count: 16000), after: 0.2, at: 10)  // 1 s of speech
    #expect(gate.gain(at: 11.4) < 1)
    #expect(gate.gain(at: 11.6) == 1)
}
