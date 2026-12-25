import EzraDictation
import Foundation
import Testing

@Suite struct ModelRecordTests {
    private struct Failed: Error {}

    /// Each one is another process of the keyboard, with the same defaults.
    private let suite = "model-\(UUID().uuidString)"
    private var keyboard: ModelRecord { ModelRecord(suite: suite) }

    private func forget() { UserDefaults.standard.removePersistentDomain(forName: suite) }

    /// iOS ends the keyboard in the middle, so nothing after the start is ever written.
    private func endInTheMiddle() { try? keyboard.attempt("small") { throw Failed() } }

    @Test func aPreparedModelIsRemembered() {
        defer { forget() }
        #expect(!keyboard.isPrepared("small"))
        keyboard.setPrepared("small")
        #expect(keyboard.isPrepared("small"))
        #expect(!keyboard.isPrepared("small after an update"))
    }

    @Test func afterTwoThatDidNotEndNoneStartsByItself() {
        defer { forget() }
        endInTheMiddle()
        #expect(keyboard.mayTryByItself("small"))
        endInTheMiddle()
        #expect(!keyboard.mayTryByItself("small"))

        // The third keyboard tries nothing, and goes. The fourth must not try again.
        keyboard.leave()
        #expect(!keyboard.mayTryByItself("small"))
        // A new version or another model starts from the beginning.
        #expect(keyboard.mayTryByItself("small after an update"))

        // A tap of the user may, and if that works, all is forgiven.
        keyboard.attempt("small") {}
        #expect(keyboard.mayTryByItself("small"))
    }

    @Test func goingAwayInTheMiddleCountsForNothing() {
        defer { forget() }
        for _ in 0..<3 {
            let keyboard = keyboard
            try? keyboard.attempt("small") {
                keyboard.leave()
                throw Failed()
            }
            #expect(keyboard.mayTryByItself("small"))
        }
    }
}
