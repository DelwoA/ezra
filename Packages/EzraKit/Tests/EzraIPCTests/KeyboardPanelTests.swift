import Foundation
import Testing

@testable import EzraIPC

@Suite struct KeyboardPanelTests {
    private static let running: [DictationClient.State] = [
        .preparing, .recording(since: .distantPast), .transcribing,
    ]
    private static let failures: [DictationClient.State] = [.failed(.noSpeech), .hostSilent]

    private var panel = KeyboardPanel()

    /// Typing must work first, also without Full Access.
    @Test mutating func opensWithTheKeys() {
        #expect(panel.content == .keys)
        let atRest: [DictationClient.State?] = [
            nil, .needsSetup(nil), .sessionOff, .ready, .resultWaiting(mayBeInserted: false),
        ]
        for state in atRest + Self.failures {
            panel.follow(state)
            #expect(panel.content == .keys, "\(String(describing: state))")
        }
    }

    /// Also after the handoff, when a keyboard comes back in the middle of a recording.
    @Test(arguments: running)
    mutating func aDictationShowsTheSheetUntilItsTextIsThere(state: DictationClient.State) {
        panel.follow(state)
        #expect(panel.content == .listening)
        panel.follow(.ready)
        #expect(panel.content == .keys)
    }

    @Test(arguments: failures)
    mutating func aFailureStaysOnTheSheetUntilItIsClosed(failure: DictationClient.State) {
        panel.follow(.recording(since: .distantPast))
        panel.follow(failure)
        panel.follow(failure)
        #expect(panel.content == .notice)
        panel.close()
        panel.follow(failure)
        #expect(panel.content == .keys, "it must not come back over the keys")
    }

    @Test mutating func tryingAgainGoesBackToListening() {
        panel.follow(.transcribing)
        panel.follow(.failed(.noSpeech))
        panel.follow(.preparing)
        #expect(panel.content == .listening)
    }

    /// For example without Full Access, or if iOS refused to open the app.
    @Test(arguments: [nil, .sessionOff, .needsSetup(.needsModel)] as [DictationClient.State?])
    mutating func anExplanationStaysUntilItIsClosed(state: DictationClient.State?) {
        panel.follow(.preparing)
        panel.explain()
        panel.follow(state)
        #expect(panel.content == .notice)
        panel.close()
        panel.follow(state)
        #expect(panel.content == .keys)
    }

    @Test mutating func anExplanationGoesAwayOnceDictationWorks() {
        panel.explain()
        panel.follow(.ready)
        #expect(panel.content == .keys)
    }

    @Test mutating func aCancelledHandoffGoesBackToTheKeys() {
        panel.follow(.preparing)
        panel.follow(.sessionOff)
        #expect(panel.content == .keys)
    }

    /// The same with a real client: the sheet opens with the tap and closes with the insertion.
    @Test mutating func followsAWholeDictation() {
        let world = TwoProcesses()
        world.launchHost()
        world.showKeyboard()
        panel.follow(world.client.state)
        #expect(panel.content == .keys)
        world.startRecording()
        panel.follow(world.client.state)
        #expect(panel.content == .listening)
        world.finishRecording()
        world.refresh()
        panel.follow(world.client.state)
        #expect(panel.content == .keys)
        #expect(world.document == ["Hello"])
    }
}

@Suite struct ModeChoiceTests {
    @Test func startsWithPromptAndTogglesBothWays() {
        var choice = ModeChoice()
        #expect(choice.mode == .prompt)
        choice.toggle()
        #expect(choice.mode == .dictation)
        choice.toggle()
        #expect(choice.mode == .prompt)
    }

    @Test func aNewDefaultInTheAppReplacesTheChoice() {
        var choice = ModeChoice(mode: .prompt, appDefault: .prompt)
        choice.follow(appDefault: .dictation)
        #expect(choice.mode == .dictation)
    }

    @Test func theSameDefaultLeavesTheChoiceAlone() {
        var choice = ModeChoice()
        choice.follow(appDefault: .prompt)
        choice.toggle()
        // The status repeats the default all the time, also to a keyboard that has just started.
        var restarted = ModeChoice(mode: choice.mode, appDefault: choice.appDefault)
        restarted.follow(appDefault: .prompt)
        #expect(restarted.mode == .dictation)
    }

    @Test func anAppThatSaysNothingChangesNothing() {
        var choice = ModeChoice(mode: .dictation, appDefault: .dictation)
        choice.follow(appDefault: nil)
        #expect(choice == ModeChoice(mode: .dictation, appDefault: .dictation))
    }

    @Test func theDefaultReachesTheKeyboard() {
        let world = TwoProcesses()
        world.launchHost()
        world.showKeyboard()
        #expect(world.client.defaultMode == .prompt)
        world.host?.publish(setup: .ready, hapticsEnabled: true, defaultMode: .dictation, now: world.now)
        world.refresh()
        #expect(world.client.defaultMode == .dictation)
        // The app is gone, but its last word still counts.
        world.killHost()
        world.restartKeyboard()
        #expect(world.client.defaultMode == .dictation)
    }

    /// `defaultMode` is an optional addition to version 1, so a status without it is still readable.
    @Test func aStatusWithoutTheFieldIsStillReadable() throws {
        let world = TwoProcesses()
        world.launchHost()
        world.killHost()
        var status = try #require(try world.hostStore.readStatus())
        status.defaultMode = nil
        try world.hostStore.writeStatus(status)
        world.showKeyboard()
        #expect(world.client.defaultMode == nil)
        #expect(world.client.state != .needsSetup(nil), "the status was read")
    }
}
