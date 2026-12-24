import Foundation
import Testing

@testable import EzraIPC

/// A recording that ended before the user stopped it. Its text must not get lost, not come twice, and not go into the
/// wrong place, although the user may be on the phone for longer than any other text is kept.
@Suite struct CutOffDeliveryTests {
    private let world = TwoProcesses()

    private func record() throws -> UUID {
        world.launchHost()
        world.setSession(expiresAt: world.now + 60)
        world.showKeyboard()
        world.startRecording()
        return try #require(world.requestId)
    }

    private func result(_ id: UUID) throws -> ResultRecord? { try world.keyboardStore.readResult(id) }

    // MARK: The normal way

    @Test func theTextArrivesAndTheKeyboardKnowsWhy() throws {
        let id = try record()
        #expect(!world.client.wasCutOff)
        world.host?.startedTranscribing(id, wasCutOff: true, now: world.now)
        world.setSession(expiresAt: nil)
        #expect(world.refresh() == .transcribing)
        #expect(world.client.wasCutOff)
        world.host?.complete(id, text: "Hello", now: world.now)
        #expect(world.refresh() == .sessionOff, "the microphone is gone")
        #expect(world.document == ["Hello"])
        #expect(world.client.wasCutOff)
        world.runHost()
        #expect(try result(id) == nil, "delivered text is not kept")
    }

    // Bug: the next dictation says that it stopped early, and its text stays for a day.
    @Test func theNextDictationIsANormalOneAgain() throws {
        _ = try record()
        world.cutOffRecording()
        world.refresh()
        world.setSession(expiresAt: world.now + 60)
        world.showKeyboard()
        world.startRecording()
        #expect(!world.client.wasCutOff)
        let id = try #require(world.requestId)
        world.finishRecording(text: "Again")
        #expect(try result(id)?.keepUntil == nil)
        #expect(world.host?.status.wasCutOff == nil)
        world.refresh()
        #expect(world.document == ["Hello", "Again"])
        #expect(!world.client.wasCutOff)
    }

    // MARK: A long call

    // Bug: the text is deleted after 10 minutes, or it goes into a chat that the user has opened since.
    @Test(arguments: [true, false], [true, false])
    func aCallOfFortyMinutesLeavesTheTextToTheUser(isSameField: Bool, isSameProcess: Bool) throws {
        let id = try record()
        world.hideKeyboard()
        world.cutOffRecording()
        world.wait(40 * 60)
        world.host?.cleanUp(now: world.now)
        if !isSameField { world.field = UUID() }
        if isSameProcess { world.showKeyboard() } else { world.restartKeyboard() }
        #expect(world.client.state == .resultWaiting(mayBeInserted: false))
        #expect(world.document.isEmpty, "nobody expects it any more")
        #expect(world.client.wasCutOff)
        #expect(world.tapChip())
        #expect(world.document == ["Hello"])
        world.runHost()
        #expect(try result(id) == nil)
    }

    @Test func aShortCallPutsTheTextWhereItWasAskedFor() throws {
        _ = try record()
        world.hideKeyboard()
        world.cutOffRecording()
        world.wait(9 * 60)
        world.restartKeyboard()
        #expect(world.document == ["Hello"])
    }

    // Bug: the text goes into another chat, because the call was short.
    @Test func anotherFieldOnlyGetsAnOffer() throws {
        _ = try record()
        world.cutOffRecording()
        world.field = UUID()
        #expect(world.refresh() == .resultWaiting(mayBeInserted: false))
        #expect(world.document.isEmpty)
    }

    // Bug: a clock that was set back makes an old text look new.
    @Test func aClockThatWasSetBackOnlyGivesAnOffer() throws {
        _ = try record()
        world.cutOffRecording()
        world.wait(-60 * 60)
        #expect(world.refresh() == .resultWaiting(mayBeInserted: false))
        #expect(world.document.isEmpty)
    }

    // Bug: dictated text stays on the iPhone for longer than a day.
    @Test func afterADayItIsGone() throws {
        let id = try record()
        world.cutOffRecording()
        world.wait(24 * 60 * 60 - 1)
        world.killHost()
        world.launchHost()
        world.restartKeyboard()
        #expect(world.client.state == .resultWaiting(mayBeInserted: false))
        world.wait(1)
        #expect(world.refresh() == .sessionOff)
        #expect(!world.tapChip())
        world.host?.cleanUp(now: world.now)
        #expect(try result(id) == nil)
    }

    // Bug: iOS pauses the app at the cut, and the user opens it the next day. The day is over before there is a text.
    @Test func aTextThatIsWrittenLateStillGetsItsTenMinutes() throws {
        let id = try record()
        let cut = world.now
        world.host?.startedTranscribing(id, wasCutOff: true, now: cut)
        world.wait(23 * 60 * 60)
        let end = world.host?.complete(id, text: "Hello", now: world.now)
        #expect(end == cut + 24 * 60 * 60, "a day after the cut, not after the text")

        let other = TwoProcesses()
        other.launchHost()
        other.showKeyboard()
        other.startRecording()
        other.host?.startedTranscribing(other.requestId!, wasCutOff: true, now: other.now)
        other.wait(30 * 60 * 60)
        #expect(other.host?.complete(other.requestId!, text: "Hello", now: other.now) == other.now + 600)
        other.restartKeyboard()
        #expect(other.client.state == .resultWaiting(mayBeInserted: false))
    }

    // MARK: Crashes and lost signals

    // Bug: the keyboard says "tap the mic" while the paused app still has the sound, and that tap throws it away.
    @Test(arguments: [true, false])
    func aPausedAppStillHasTheText(isSameProcess: Bool) throws {
        let id = try record()
        world.host?.startedTranscribing(id, wasCutOff: true, now: world.now)
        world.setSession(expiresAt: nil)
        world.losesSignals = true
        world.refresh()
        world.hideKeyboard()
        world.wait(3 * 60)
        if isSameProcess { world.showKeyboard() } else { world.restartKeyboard() }
        world.wait(4)
        #expect(world.refresh() == .soundWaiting)
        // The user opens the app, which goes on where it was.
        world.host?.complete(id, text: "Hello", now: world.now)
        world.refresh()
        #expect(world.document == ["Hello"])
    }

    // Bug: "Get the text" gives the text up, because it looks like a second dictation to the paused app, or because iOS
    // refuses to open the app.
    @Test(arguments: [true, false], [true, false])
    func getTheTextWakesAPausedApp(isRefused: Bool, byMicrophone: Bool) throws {
        let id = try record()
        world.host?.startedTranscribing(id, wasCutOff: true, now: world.now)
        world.setSession(expiresAt: nil)
        world.losesSignals = true
        world.wait(4)
        #expect(world.refresh() == .soundWaiting)
        world.client.dismissFailure(now: world.now)
        #expect(world.client.state == .soundWaiting, "typing does not hide it")
        let action = byMicrophone ? world.tapMic() : world.client.getText(now: world.now)
        guard case .open = action else { return #expect(Bool(false), "the app has to come to the front") }
        #expect(world.client.state == .transcribing)
        if isRefused {
            world.client.handoffFailed(now: world.now)
            #expect(world.client.state == .soundWaiting)
        }
        // The app comes to the front, by the link or by hand, and goes on where it was.
        world.wait(5)
        world.losesSignals = false
        #expect(world.host?.isExpected(handoff: id, now: world.now) == true)
        #expect(world.openApp() == nil, "its own run has the sound")
        world.host?.complete(id, text: "Hello", now: world.now)
        world.showKeyboard()
        #expect(world.document == ["Hello"])
        #expect(world.client.wasCutOff)
    }

    // Bug: the keyboard sends the user to the app for a text that died with it, because the iPhone was too full to save
    // the sound.
    @Test func anAppThatDiesBeforeItReportsTheCutHasNothing() throws {
        _ = try record()
        world.killHost()
        world.wait(4)
        #expect(world.refresh() == .hostSilent)
    }

    @Test func theHostDiesBeforeTheText() throws {
        let id = try record()
        world.host?.startedTranscribing(id, wasCutOff: true, now: world.now)
        world.killHost()
        world.wait(4)
        #expect(world.refresh() == .soundWaiting, "the app may only be paused")
        world.launchHost()
        #expect(world.host?.status.wasCutOff == nil, "there is no text to explain")
        world.client.dismissFailure(now: world.now)
        world.refresh()
        #expect(!world.client.wasCutOff)
    }

    @Test(arguments: [true, false])
    func theHostDiesBetweenTheTextAndReady(hasStartedAgain: Bool) throws {
        let id = try record()
        world.host?.startedTranscribing(id, wasCutOff: true, now: world.now)
        let keepUntil = world.now + 24 * 60 * 60
        try world.hostStore.writeResult(
            ResultRecord(requestId: id, text: "Hello", completedAt: world.now, keepUntil: keepUntil))
        world.killHost()
        world.wait(40 * 60)
        if hasStartedAgain { world.launchHost() }
        world.restartKeyboard()
        #expect(world.client.state == .resultWaiting(mayBeInserted: false))
        #expect(world.tapChip())
        #expect(world.document == ["Hello"])
    }

    @Test(arguments: [TwoProcesses.CrashPoint.beforeInserting, .afterInserting])
    func theKeyboardDiesDuringTheInsertion(point: TwoProcesses.CrashPoint) throws {
        _ = try record()
        world.cutOffRecording()
        world.refresh(crashingAt: point)
        #expect(world.client.state == .resultWaiting(mayBeInserted: true))
        world.wait(40 * 60)
        world.restartKeyboard()
        #expect(world.client.state == .resultWaiting(mayBeInserted: true), "still in doubt after a long call")
        #expect(world.document.count == (point == .afterInserting ? 1 : 0), "only the user can tell")
    }

    @Test func lostAndRepeatedSignalsChangeNothing() throws {
        let id = try record()
        world.losesSignals = true
        world.cutOffRecording()
        for _ in 0..<3 {
            world.wait(1)
            world.refresh()
        }
        #expect(world.document == ["Hello"])
        world.losesSignals = false
        for _ in 0..<3 { world.readIntent() }
        // The app reports the same end once more.
        world.host?.startedTranscribing(id, wasCutOff: true, now: world.now)
        world.host?.complete(id, text: "Hello", now: world.now)
        world.refresh()
        #expect(world.document == ["Hello"])
    }

    // MARK: Text that nobody can insert any more

    // Bug: what the user has replaced or thrown away stays in a file for a day.
    @Test(arguments: [true, false], [true, false])
    func aReplacedOrCancelledTextGoesAtOnce(isCancelled: Bool, hostHasDied: Bool) throws {
        let id = try record()
        world.cutOffRecording()
        if hostHasDied { world.killHost() }
        if isCancelled {
            // The keyboard has not seen the text when the user taps X.
            #expect(world.client.cancel(now: world.now))
        } else {
            // A keyboard has died around the insertion, so only the user knows whether the text is there. The first tap
            // on the microphone says so.
            world.refresh(crashingAt: .beforeInserting)
            #expect(world.client.wasCutOff)
            #expect(world.tapMic() == .explain)
            #expect(world.client.state == .resultWaiting(mayBeInserted: true))
            world.tapMic()
        }
        #expect(isCancelled || !world.client.wasCutOff, "the new dictation is not cut off")
        #expect(try result(id) != nil)
        if hostHasDied { world.launchHost() } else { world.runHost() }
        #expect(try result(id) == nil)
        world.refresh()
        #expect(world.document.isEmpty)
    }

    // Bug: the phone restarts, the app starts before the first unlock, cannot read the intent, and deletes the text.
    @Test func anIntentThatCannotBeReadDeletesNothing() throws {
        let id = try record()
        world.cutOffRecording()
        let intent = world.directory.appending(path: "ipc/intent.json").path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: intent)
        world.killHost()
        world.launchHost()
        #expect(try result(id) != nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: intent)
        world.refresh()
        #expect(world.document == ["Hello"])
    }

    // Bug: the report about an old recording comes late and marks the one that runs now, or its text.
    @Test func aLateReportDoesNotMarkTheNextRecording() throws {
        let old = try record()
        world.client.cancel(now: world.now)
        world.runHost()
        world.startRecording()
        let id = try #require(world.requestId)
        world.host?.startedTranscribing(old, wasCutOff: true, now: world.now)
        #expect(world.host?.status.phase == .recording && world.host?.status.wasCutOff == nil)
        world.host?.startedTranscribing(id, now: world.now)
        world.host?.startedTranscribing(old, wasCutOff: true, now: world.now)
        world.host?.complete(id, text: "Hello", now: world.now)
        let result = try #require(try result(id))
        #expect(result.keepUntil == nil)
    }
}
