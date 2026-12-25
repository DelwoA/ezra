import Testing

@testable import EzraFormatting

@Suite struct FieldArrivalTests {
    /// Catches a question about the field while iOS replaces it, which ended the keyboard on an iPhone. And one that
    /// waits although iOS is done.
    @Test func nobodyAsksBetweenTheTwoCallsOfIOS() {
        var arrival = FieldArrival()
        #expect(arrival.rest(at: 5) == 0)
        arrival.begin(at: 5)
        #expect(arrival.rest(at: 5) >= 0.002)
        #expect(arrival.rest(at: 5.001) > 0)
        arrival.end()
        #expect(arrival.rest(at: 5.001) == 0)
    }

    /// Catches a keyboard that stands still, for each question again, because the second call has not come yet.
    @Test func theKeyboardWaitsOnceAndOnlyBriefly() {
        var arrival = FieldArrival()
        arrival.begin(at: 5)
        let rest = arrival.rest(at: 5)
        #expect(rest < 0.008, "longer than a frame of the fastest iPhone")
        #expect(arrival.rest(at: 5.01) == 0)
        // The next field counts from its own start.
        arrival.begin(at: 9)
        #expect(arrival.rest(at: 9) > 0)
    }
}
