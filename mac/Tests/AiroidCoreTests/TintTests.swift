import Testing
@testable import AiroidCore

@Test func everyAccentCanBeReadOnEitherPage() {
    for color in [0xC5E384, 0x9ED4C3, 0xBFB3E3, 0x000000, 0xFFFFFF, 0xFFFF00, 0x0000FF] {
        for ground in [0x272727, 0xFFFFFF] {
            let shown = Tint.legible(color, on: ground)
            #expect(Tint.contrast(shown, ground) >= 4.5)
            #expect(Tint.contrast(Tint.ink(on: shown), shown) >= 4.5)
        }
    }
    #expect(Tint.legible(0x9ED4C3, on: 0x272727) == 0x9ED4C3)  // a pastel stays as picked in the dark
}
