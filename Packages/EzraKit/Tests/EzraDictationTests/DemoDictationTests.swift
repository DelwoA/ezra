import EzraDictation
import Testing

@Suite struct DemoDictationTests {
    /// The keyboard hears of it only through the name of a model. Catches a UI test that dictates without what it asked for.
    @Test func theKeyboardFindsWhatTheAppWasStartedWith() throws {
        for event in DemoDictation.Event.allCases {
            let demo = try #require(DemoDictation(arguments: ["app", "--demo", "--\(event.rawValue)"]))
            #expect(demo.events == [event])
            #expect(DemoDictation(model: demo.model) == demo)
        }
        #expect(DemoDictation(arguments: ["app", "--cut-off"]) == nil)
        #expect(DemoDictation(model: "small.en") == nil)
    }
}
