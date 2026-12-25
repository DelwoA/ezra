import Testing

@testable import EzraFormatting

@Suite struct FieldArrivalTests {
    /// Catches a lookup that asks for the field while iOS replaces it, which ended the keyboard on an iPhone. And one
    /// that waits although iOS is done.
    @Test func nobodyAsksBetweenTheTwoCallsOfIOS() {
        var arrival = FieldArrival()
        #expect(!arrival.isUnderWay(at: 5))
        arrival.begin(at: 5)
        #expect(arrival.isUnderWay(at: 5))
        #expect(arrival.isUnderWay(at: 5.01))
        arrival.end()
        #expect(!arrival.isUnderWay(at: 5.01))
    }

    /// Catches a keyboard without words, Undo and results, because the second call never came.
    @Test func aMissingSecondCallHoldsNothingUpForLong() {
        var arrival = FieldArrival()
        arrival.begin(at: 5)
        #expect(!arrival.isUnderWay(at: 5.2))
        // The next field counts from its own start.
        arrival.begin(at: 9)
        #expect(arrival.isUnderWay(at: 9.05))
    }
}
