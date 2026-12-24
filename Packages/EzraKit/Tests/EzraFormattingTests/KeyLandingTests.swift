import Testing

@testable import EzraFormatting

@Suite struct KeyLandingTests {
    private func log(on key: Key, held: [Key]) -> [String] {
        var log: [String] = []
        KeyLanding.land(
            on: key, held: held, actsAtOnce: !key.typesOnRelease, feel: { log.append("feel \($0)") },
            type: { log.append("type \($0)") })
        return log
    }

    /// Catches the lag of fast typing: the haptic for a key waited until the letter before it was in the text.
    @Test func theFingerFeelsTheKeyBeforeAnyTextChanges() {
        #expect(
            log(on: .character("b"), held: [.character("a")])
                == ["feel \(Key.character("b"))", "type \(Key.character("a"))"])
        #expect(
            log(on: .delete, held: [.character("a")])
                == ["feel \(Key.delete)", "type \(Key.character("a"))", "type \(Key.delete)"])
    }

    /// Catches a letter typed twice, when it lands and when it lifts, and a held shift or delete that acts again
    /// with the next letter.
    @Test func eachKeyActsOnce() {
        #expect(log(on: .character("a"), held: []) == ["feel \(Key.character("a"))"])
        #expect(log(on: .shift, held: []) == ["feel \(Key.shift)", "type \(Key.shift)"])
        #expect(log(on: .character("a"), held: [.shift, .delete]) == ["feel \(Key.character("a"))"])
    }
}
