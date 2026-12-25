import Foundation
import Testing

@testable import EzraDictation

@Suite struct DraftHealthTests {
    private struct EngineBroke: Error {}
    private let health = DraftHealth()

    /// Catches live words that end after one hiccup, and a phone that is busy with drafts that come to nothing.
    @Test func twoBadDraftsInARowEndThem() {
        health.draftFailed(EngineBroke())
        health.draftRan(for: .seconds(1), wasCancelled: false)
        health.draftRan(for: .seconds(4), wasCancelled: false)
        #expect(health.end == nil, "the good one in between started the count again")
        health.draftFailed(CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "secret words"]))
        #expect(health.end == .failing("NSCocoaErrorDomain 4"))
        health.draftRan(for: .seconds(1), wasCancelled: false)
        #expect(health.end != nil, "nothing brings them back")
    }

    /// Catches a short dictation that hides two slow drafts, or counts as one.
    @Test func aDraftThatWasCancelledEarlySaysNothing() {
        health.draftRan(for: .seconds(4), wasCancelled: true)
        for _ in 1...3 { health.draftRan(for: .seconds(3), wasCancelled: true) }
        #expect(health.end == nil)
        health.draftRan(for: .milliseconds(3_001), wasCancelled: true)
        #expect(health.end == .slow)
    }

    /// Catches a final text that waits more than once.
    @Test func oneDraftThatIsSlowToStopEndsThem() {
        health.draftStopped(after: .milliseconds(300))
        #expect(health.end == nil)
        health.draftStopped(after: .milliseconds(301))
        #expect(health.end == .slowToStop)
    }

    /// Catches a comparison the wrong way round, which nobody would see before a phone is hot.
    @Test func aCriticallyHotPhoneOrAnEmptyBatteryMakesNoDrafts() {
        let states: [ProcessInfo.ThermalState] = [.nominal, .fair, .serious, .critical]
        #expect(states.map { Drafts.mayRun(at: $0, isLowPowerMode: false) } == [true, true, true, false])
        #expect(states.allSatisfy { !Drafts.mayRun(at: $0, isLowPowerMode: true) })
    }
}
