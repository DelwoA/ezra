import Foundation
import Testing

@testable import EzraSetup

private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

@Suite struct KeyboardEvidenceTests {
    // Bug: the tick needs the marker, so it stays empty right after the user added the keyboard.
    @Test func theListOfActiveKeyboardsIsEnoughForTheTick() {
        let evidence = KeyboardEvidence(isListed: true)
        #expect(evidence.isAdded)
        #expect(evidence.fullAccess == .unconfirmed)
    }

    // Bug: the tick stays after the user removed the keyboard, because the old marker is still there.
    @Test func aRemovedKeyboardLosesBothTicks() {
        let evidence = KeyboardEvidence(isListed: false, reportedAt: now)
        #expect(!evidence.isAdded)
        #expect(evidence.fullAccess == .unconfirmed)
    }

    // Bug: an iPhone that does not say which keyboards are active keeps every user on the keyboard page.
    @Test func withoutTheListTheMarkerCounts() {
        #expect(!KeyboardEvidence(isListed: nil).isAdded)
        #expect(KeyboardEvidence(isListed: nil, reportedAt: now).isAdded)
        #expect(KeyboardEvidence(isListed: nil, reportedAt: now).fullAccess == .on)
    }

    // Bug: the keyboard was removed and added again, and the old marker still claims Full Access.
    @Test func addingTheKeyboardAgainNeedsANewReport() {
        var evidence = KeyboardEvidence(isListed: true, reportedAt: now)
        evidence.update(isListed: false, now: now + 10)
        evidence.update(isListed: true, now: now + 20)
        #expect(evidence.isAdded)
        #expect(evidence.fullAccess == .unconfirmed)
        evidence.reportedAt = now + 30
        #expect(evidence.fullAccess == .on)
    }

    // Bug: Full Access is turned off later, and the app still shows the tick.
    @Test func aSilentKeyboardMeansFullAccessIsOff() {
        var evidence = KeyboardEvidence(isListed: true, reportedAt: now)
        evidence.checkReport(since: now + 100, now: now + 104)
        #expect(evidence.fullAccess == .off)
        // On again, and the keyboard opened.
        evidence.reportedAt = now + 200
        #expect(evidence.fullAccess == .on)
    }

    // Bug: the keyboard was faster than the app, and the app calls it silent.
    @Test func aReportFromJustBeforeCounts() {
        var evidence = KeyboardEvidence(isListed: true, reportedAt: now)
        evidence.checkReport(since: now + 1, now: now + 5)
        #expect(evidence.fullAccess == .on)
    }

    // Bug: the page still says "off" after the user came back from switching it on.
    @Test func goingToSettingsForgetsTheSilence() {
        var evidence = KeyboardEvidence(isListed: true)
        evidence.checkReport(since: now, now: now + 4)
        #expect(evidence.fullAccess == .off)
        evidence.forgetSilence()
        #expect(evidence.fullAccess == .unconfirmed)
    }
}

@Suite struct GapTests {
    private let working = KeyboardEvidence(isListed: true, reportedAt: now)
    private let silent = KeyboardEvidence(isListed: true, silentAt: now)

    // Bug: the home page says "Ready" while dictation cannot work, or complains while it can.
    @Test func onlyACompleteSetupHasNoGap() {
        #expect(facts(.ready, .allowed, working).gap == nil)
        #expect(facts(.ready, .denied, working).gap == .microphone)
        #expect(facts(.ready, .notAsked, working).gap == .microphone)
        #expect(facts(.ready, .allowed).gap == .keyboard)
        #expect(facts(.ready, .allowed, silent).gap == .fullAccess)
        #expect(facts(.missing, .allowed, working).gap == .model)
        #expect(facts(.ready, .allowed, .init(isListed: true)).gap == .unopenedKeyboard)
    }

    // Bug: the user is told to wait for the model while there is something they could do.
    @Test func whatTheUserCanDoComesBeforeWaiting() {
        #expect(facts(.downloading, .allowed, silent).gap == .fullAccess)
        #expect(facts(.preparing, .allowed, working).gap == .waitingForModel)
    }
}

@Suite struct TryStageTests {
    private let ready = facts(.ready, .allowed, .init(isListed: true, reportedAt: now))

    private func stage(
        _ keyboard: TryStage.Keyboard, _ facts: SetupFacts, _ dictation: TryStage.Dictation = .idle,
        hasDictated: Bool = false
    ) -> TryStage {
        TryStage(keyboard: keyboard, dictation: dictation, hasDictated: hasDictated, facts: facts)
    }

    // Bug: the page asks for the next step before the user has done this one.
    @Test func eachStepFollowsTheLast() {
        #expect(stage(.none, ready) == .tapField)
        #expect(stage(.other, ready) == .chooseKeyboard)
        #expect(stage(.own, ready) == .speak)
        #expect(stage(.own, ready, .recording) == .listening)
        #expect(stage(.own, ready, .transcribing) == .transcribing)
        #expect(stage(.own, ready, hasDictated: true) == .worked)
    }

    // Bug: the page says "tap the orange mic" while it is grey.
    @Test func whatBlocksTheMicrophoneIsSaidFirst() {
        let keyboard = KeyboardEvidence(isListed: true, reportedAt: now)
        #expect(stage(.own, facts(.ready, .denied, keyboard)) == .microphoneOff)
        #expect(stage(.own, facts(.downloading, .allowed, keyboard)) == .modelNotReady)
        let silent = KeyboardEvidence(isListed: true, silentAt: now)
        #expect(stage(.own, facts(.ready, .allowed, silent)) == .fullAccessOff)
        // The way out stays when the user hides the keyboard.
        #expect(stage(.none, facts(.ready, .allowed, silent)) == .fullAccessOff)
    }
}
