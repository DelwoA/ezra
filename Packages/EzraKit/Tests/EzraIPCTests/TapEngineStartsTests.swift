import Testing

@testable import EzraIPC

@Suite struct TapEngineStartsTests {
    private let tap = KeyboardFeedback.Tap(intensity: 0.5, sharpness: 0.3)
    private let now = ContinuousClock.now

    /// Catches a key that is never felt: the keyboard went and came back before its first start had ended, and that
    /// start then played the tap on an engine that was stopped.
    @Test func aStartFromBeforeTheKeyboardWentCountsForNothing() {
        var starts = TapEngineStarts()
        let old = starts.begin()
        starts.rest()
        let new = starts.begin()
        let waits = starts.holds(tap)
        #expect(waits)
        #expect(starts.end(old, runs: true, now: now) == nil)
        #expect(starts.end(new, runs: true, now: now) == tap)
    }

    /// Catches a tap out of nowhere when the keyboard comes back.
    @Test func whatWasMissedGoesWithTheKeyboard() {
        var starts = TapEngineStarts()
        _ = starts.begin(for: tap)
        starts.rest()
        let new = starts.begin()
        #expect(starts.end(new, runs: true, now: now) == nil)
    }

    /// Catches an engine that stays silent, because the start for the first missed tap blocks all later ones.
    @Test(arguments: [true, false])
    func aMissedTapCanStartItAgain(runs: Bool) {
        var starts = TapEngineStarts()
        let first = starts.begin(for: tap)
        #expect(starts.end(first, runs: runs, now: now) == (runs ? tap : nil))
        let waits = starts.holds(tap)
        #expect(!waits)
    }

    /// Catches two quick keys that are felt in the wrong order, or the first of them after the finger has long gone.
    @Test func whileTheEngineStartsOnlyTheLastTapWaits() {
        var starts = TapEngineStarts()
        let number = starts.begin(for: tap)
        let last = KeyboardFeedback.Tap(intensity: 0.4, sharpness: 0.6)
        let waits = starts.holds(last)
        #expect(waits)
        #expect(starts.end(number, runs: true, now: now) == last)
    }

    /// Catches a keyboard without Full Access that asks for the engine with every key, before the text goes in. And
    /// one that never asks again.
    @Test func whereIOSRefusesTheEngineTheKeysStopAsking() {
        var starts = TapEngineStarts()
        #expect(starts.end(starts.begin(), runs: false, now: now) == nil)
        #expect(starts.letsTry(now: now))
        #expect(starts.end(starts.begin(for: tap), runs: false, now: now) == nil)
        #expect(!starts.letsTry(now: now))
        #expect(!starts.letsTry(now: now + .seconds(9)))
        #expect(starts.letsTry(now: now + .seconds(10)))

        // The user may have given Full Access meanwhile.
        _ = starts.begin()
        #expect(starts.letsTry(now: now))
    }

    /// Catches a day of single failures that adds up to silence.
    @Test func aTapThatPlaysMakesUpForAFailure() {
        var starts = TapEngineStarts()
        for _ in 0..<5 {
            starts.failed(now: now)
            #expect(starts.letsTry(now: now))
            starts.recovered()
        }
    }
}
