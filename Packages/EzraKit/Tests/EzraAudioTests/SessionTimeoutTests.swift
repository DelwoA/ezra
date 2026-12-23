import Testing

@testable import EzraAudio

@Suite struct SessionTimeoutTests {
    /// Catches a default that differs from what the review notes and the privacy texts promise.
    @Test func withoutAChoiceTheMicrophoneStaysReadyForOneMinute() {
        #expect(SessionTimeout(storedMinutes: nil).duration == .seconds(60))
    }

    /// Catches a new default that overrides people who chose, and Off read as "never chose".
    @Test(arguments: SessionTimeout.allCases)
    func aStoredChoiceWinsOverTheDefault(choice: SessionTimeout) {
        #expect(SessionTimeout(storedMinutes: choice.rawValue) == choice)
    }

    /// Catches a damaged or withdrawn number that turns into Off, or into a session of that length.
    @Test func anUnknownNumberCountsAsNoChoice() {
        #expect(SessionTimeout(storedMinutes: 7) == .standard)
    }
}
