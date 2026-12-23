import Foundation
import Testing

@testable import EzraIPC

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
        world.host?.publish(setup: .ready, options: .init(defaultMode: .dictation), now: world.now)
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

/// The user switches between Prompt and Dictation while speaking.
@Suite struct ModeSwitchTests {
    private let world = TwoProcesses()

    init() {
        world.launchHost()
        world.showKeyboard()
    }

    @Test func theHostHearsAboutItDuringTheRecording() throws {
        world.startRecording()
        let id = try #require(world.requestId)
        #expect(world.client.setMode(.dictation, now: world.now))
        #expect(world.client.state == .recording(since: world.now), "the recording goes on")
        world.runHost()
        world.readIntent()
        #expect(
            world.commands == [
                .start(requestId: id, mode: .prompt), .setMode(requestId: id, mode: .dictation),
            ], "once, however often it reads")
        // The recording may now end by itself, at the limit or because the session ends.
        world.finishRecording()
        world.refresh()
        #expect(world.document == ["Hello"])
    }

    @Test func aLostSignalIsMadeUpForByTheStop() throws {
        world.startRecording()
        world.losesSignals = true
        #expect(world.client.setMode(.dictation, now: world.now))
        world.runHost()
        world.losesSignals = false
        #expect(world.tapMic(mode: .dictation) == .stopped)
        world.runHost()
        #expect(world.commands.last == .finish(requestId: try #require(world.requestId), mode: .dictation))
    }

    @Test func aHostThatHasNotStartedYetStartsWithTheNewMode() throws {
        world.tapMic()
        #expect(world.client.setMode(.dictation, now: world.now))
        world.runHost()
        #expect(world.commands == [.start(requestId: try #require(world.requestId), mode: .dictation)])
    }

    /// The switch must not make a dead host look as if it had more time, nor a late one record.
    @Test func itDoesNotExtendTheDeadline() throws {
        world.killHost()
        world.tapMic()
        let before = try #require(try world.keyboardStore.readIntent())
        world.wait(0.3)
        #expect(world.client.setMode(.dictation, now: world.now))
        let after = try #require(try world.keyboardStore.readIntent())
        #expect(after.expiresAt == before.expiresAt)
        world.wait(0.15)
        world.refresh()
        #expect(world.opened.count == 1, "the handoff still comes after 0.4 seconds")
    }

    @Test func aHostThatStartedAgainDoesNotRecord() {
        world.startRecording()
        world.killHost()
        world.client.setMode(.dictation, now: world.now)
        world.launchHost()
        world.readIntent()
        #expect(world.commands.count == 1, "only the start before the crash")
        #expect(world.refresh() == .failed(.hostRestarted))
    }

    @Test func aKeyboardThatStartedAgainCanStillSwitch() throws {
        world.startRecording()
        world.restartKeyboard()
        #expect(world.client.setMode(.dictation, now: world.now))
        world.runHost()
        #expect(world.commands.last == .setMode(requestId: try #require(world.requestId), mode: .dictation))
    }

    @Test func itIsTooLateOnceTheRecordingStopped() {
        #expect(!world.client.setMode(.dictation, now: world.now), "nothing is running")
        world.startRecording()
        #expect(!world.client.setMode(.prompt, now: world.now), "it is that mode already")
        world.tapMic()
        #expect(!world.client.setMode(.dictation, now: world.now))
        world.runHost()
        world.finishRecording()
        world.refresh()
        #expect(world.document == ["Hello"])
    }
}

/// The finger lifts from the microphone button.
@Suite struct HoldToTalkTests {
    private let world = TwoProcesses()

    init() {
        world.launchHost()
        world.showKeyboard()
    }

    @Test func liftingStopsTheRecording() throws {
        world.startRecording()
        #expect(world.client.finish(mode: .prompt, now: world.now))
        #expect(world.client.state == .transcribing)
        world.runHost()
        #expect(world.commands.last == .finish(requestId: try #require(world.requestId), mode: .prompt))
    }

    /// A tap would cancel here. A finger that lifts wants its text.
    @Test func liftingBeforeTheFirstAudioStillStops() throws {
        world.tapMic()
        world.runHost()
        world.refresh()
        #expect(world.client.state == .preparing)
        #expect(world.client.finish(mode: .prompt, now: world.now))
        world.runHost()
        let id = try #require(world.requestId)
        #expect(
            world.commands == [.start(requestId: id, mode: .prompt), .finish(requestId: id, mode: .prompt)])
        world.finishRecording()
        world.refresh()
        #expect(world.document == ["Hello"])
    }

    @Test func liftingAfterItEndedDoesNothing() {
        world.startRecording()
        world.finishRecording()
        world.refresh()
        #expect(!world.client.finish(mode: .prompt, now: world.now))
        #expect(world.document == ["Hello"])
    }
}

@Suite struct KeyboardOptionsTests {
    private let world = TwoProcesses()

    @Test func theyReachTheKeyboard() {
        world.options = .init(hapticsEnabled: false, hapticStrength: .crisp, appearance: .light)
        world.launchHost()
        world.showKeyboard()
        #expect(!world.client.hapticsEnabled)
        #expect(world.client.hapticStrength == .crisp)
        #expect(world.client.appearance == .light)
    }

    /// They are optional additions to version 1.
    @Test func aStatusWithoutThemIsStillReadable() throws {
        world.launchHost()
        world.killHost()
        var status = try #require(try world.hostStore.readStatus())
        status.hapticStrength = nil
        status.appearance = nil
        try world.hostStore.writeStatus(status)
        world.showKeyboard()
        #expect(world.client.state != .needsSetup(nil), "the status was read")
        #expect(world.client.hapticStrength == .standard)
        #expect(world.client.appearance == nil)
    }

    /// The green dot promises that the app does not have to open.
    @Test func aSessionIsLiveOnlyWhileTheHostCanRecord() {
        world.launchHost()
        world.showKeyboard()
        #expect(
            !world.client.isSessionLive(now: world.now), "the app is on screen, but the microphone is off")
        world.setSession(expiresAt: world.now + 900)
        world.refresh()
        #expect(world.client.isSessionLive(now: world.now))
        #expect(!world.client.isSessionLive(now: world.now + 900))
        world.setSession(expiresAt: nil)
        world.refresh()
        #expect(!world.client.isSessionLive(now: world.now))
        world.setSession(expiresAt: world.now + 900)
        world.killHost()
        world.showKeyboard()
        #expect(!world.client.isSessionLive(now: world.now), "nobody answers")
    }
}
