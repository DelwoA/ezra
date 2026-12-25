import Foundation
import Testing

@testable import EzraIPC

/// A dictation whose app dies before there is a text. The recording is in a file, and "Get the text" makes it a text
/// that comes exactly once. The numbers are the rows of the crash walk in section 5 of ARCHITECTURE_AND_PLAN.md.
@Suite struct SavedDictationTests {
    private static let day: TimeInterval = 24 * 60 * 60
    private let world = TwoProcesses()

    /// The user speaks for three seconds in a session, behind another app.
    private func record(in world: TwoProcesses? = nil) throws -> UUID {
        let world = world ?? self.world
        world.savesSound = true
        world.launchHost()
        world.setSession(expiresAt: world.now + 60)
        world.showKeyboard()
        world.startRecording()
        return try #require(world.requestId)
    }

    /// iOS ends the app in the middle, and the keyboard notices.
    private func recordAndKill(in other: TwoProcesses? = nil) throws -> UUID {
        let world = other ?? self.world
        let id = try record(in: world)
        world.killHost()
        // The keyboard asks every second, and nobody answers.
        for _ in 0..<4 {
            world.wait(1)
            world.refresh()
        }
        #expect(world.client.state == .soundWaiting)
        return id
    }

    /// iOS starts the app for something else, as for a finished download. Nobody sees it.
    private func launchInTheBackground() {
        world.canRecord = false
        world.launchHost()
    }

    private func isLink(_ action: DictationClient.MicAction, to id: UUID) -> Bool {
        guard case .open(let link) = action else { return false }
        return HandoffLink.requestId(in: link.url, scheme: "test") == id
    }

    private func close(_ file: String, _ isClosed: Bool) throws {
        try FileManager.default.setAttributes(
            [.posixPermissions: isClosed ? 0 : 0o600],
            ofItemAtPath: world.directory.appending(path: "ipc/\(file)").path)
    }

    // MARK: The way back

    // Rows 2 and 3. Bug: "Get the text" opens the app, and nothing happens there, or the text does not find its field.
    @Test func getTheTextAfterTheAppHasDied() throws {
        let id = try recordAndKill()
        #expect(world.client.holdsDictation)
        #expect(isLink(world.client.getText(now: world.now), to: id))
        #expect(world.client.state == .transcribing)

        world.startHost()
        #expect(world.host?.status.savesSound == true && world.host?.status.wasCutOff == true)
        #expect(world.host?.dateOfExpected(handoff: id, now: world.now) == world.now)
        #expect(world.openApp() == .recover(requestId: id))
        #expect(world.refresh() == .transcribing)
        #expect(world.openApp() == nil, "it starts once")

        world.host?.complete(id, text: "Hello", now: world.now)
        world.refresh()
        #expect(world.document == ["Hello"])
        #expect(world.client.wasCutOff, "the user did not stop it")
        #expect(!world.client.holdsDictation)
        #expect(world.sounds.files.isEmpty)
        #expect(world.requestId == id)
    }

    // Bug: a tap on the microphone starts a new dictation, and the recording of the last one is deleted.
    @Test(arguments: [true, false])
    func theMicrophoneReplacesNothing(hasStartedAgain: Bool) throws {
        let id = try recordAndKill()
        if hasStartedAgain { launchInTheBackground() }
        #expect(world.refresh() == .soundWaiting)
        for _ in 0..<3 {
            #expect(world.tapMic() == .showWaiting)
            _ = world.client.getText(now: world.now)
            world.client.handoffFailed(now: world.now)
            #expect(world.client.state == .soundWaiting, "iOS refused to open the app, and nothing is lost")
            world.client.finish(now: world.now)
            world.client.cancel(now: world.now)
            world.client.dismissFailure(now: world.now)
        }
        #expect(world.requestId == id)
        #expect(world.openApp() == .recover(requestId: id))
    }

    // Bug: the text comes by itself into another chat, or never comes back to its own.
    @Test func theTextWaitsForItsOwnField() throws {
        let id = try recordAndKill()
        let first = world.field
        world.field = UUID()
        world.restartKeyboard()
        world.wait(4)
        #expect(world.refresh() == .soundWaiting)
        #expect(isLink(world.client.getText(now: world.now), to: id))
        #expect(world.openApp() == .recover(requestId: id))
        world.host?.complete(id, text: "Hello", now: world.now)
        #expect(world.refresh() == .resultWaiting(mayBeInserted: false))
        #expect(world.document.isEmpty)
        world.field = first
        world.refresh()
        #expect(world.document == ["Hello"])
    }

    // Bug: opened by its icon, the app does not know that there is something to do, or the text goes in by itself long
    // after the user has moved on.
    @Test(arguments: [(5.0, true), (20.0, false)])
    func openedByItsIconTheAppDoesItByItself(minutes: Double, goesInByItself: Bool) throws {
        let id = try recordAndKill()
        world.hideKeyboard()
        world.wait(minutes * 60)
        #expect(world.openApp() == .recover(requestId: id))
        world.host?.complete(id, text: "Hello", now: world.now)
        world.restartKeyboard()
        #expect(world.document == (goesInByItself ? ["Hello"] : []))
        guard !goesInByItself else { return }
        #expect(world.client.state == .resultWaiting(mayBeInserted: false))
        #expect(world.client.holdsDictation)
        #expect(world.tapChip())
        #expect(world.document == ["Hello"])
        #expect(!world.client.holdsDictation)
    }

    // Bug: a tap on the microphone types the words for one chat into another, or replaces them, at once or hours after the
    // user was told.
    @Test(arguments: [true, false])
    func theMicrophoneOnlySaysThatATextWaits(comesBackLater: Bool) throws {
        let id = try recordAndKill()
        world.field = UUID()
        world.openApp()
        world.host?.complete(id, text: "Hello", now: world.now)
        #expect(world.refresh() == .resultWaiting(mayBeInserted: false))
        #expect(world.client.holdsDictation)
        #expect(world.client.waitingText == "Hello")
        #expect(world.tapMic() == .showWaiting)
        if comesBackLater {
            world.hideKeyboard()
            world.wait(3_600)
            world.showKeyboard()
        }
        #expect(world.tapMic() == .showWaiting)
        #expect(world.requestId == id)
        #expect(world.document.isEmpty)
        #expect(world.refresh() == .resultWaiting(mayBeInserted: false), "it can still be inserted")
        // Bug: the microphone does nothing for a day.
        #expect(world.client.throwAway(now: world.now))
        #expect(world.client.waitingText == nil)
        #expect(world.tapMic() == .started)
        #expect(world.requestId != id)
        #expect(world.document.isEmpty)
    }

    // Bug: after every dictation whose field is gone, the microphone needs two taps.
    @Test func anOrdinaryTextThatWaitsStopsNobody() throws {
        let id = try record()
        world.field = UUID()
        world.host?.startedTranscribing(id, now: world.now)
        world.host?.complete(id, text: "Hello", now: world.now)
        #expect(world.refresh() == .resultWaiting(mayBeInserted: false))
        #expect(!world.client.holdsDictation)
        #expect(world.tapMic() == .started)
    }

    // Bug: the home page says nothing about a text that waits in the keyboard, or still says so once the user has it or
    // its day is over, or says so after every dictation.
    @Test func theAppKnowsWhetherATextWaits() throws {
        let usual = TwoProcesses()
        let usualId = try record(in: usual)
        usual.host?.startedTranscribing(usualId, now: usual.now)
        usual.host?.complete(usualId, text: "Hello", now: usual.now)
        #expect(usual.host?.isTextWaiting(now: usual.now) == false)

        let id = try recordAndKill()
        world.hideKeyboard()
        #expect(world.openApp() == .recover(requestId: id))
        #expect(world.host?.isTextWaiting(now: world.now) == false)
        world.host?.complete(id, text: "Hello", now: world.now)
        #expect(world.host?.isTextWaiting(now: world.now) == true)
        #expect(world.host?.waitingText(now: world.now)?.isEmpty == false)
        #expect(world.host?.isTextWaiting(now: world.now + Self.day) == false)
        world.showKeyboard()
        #expect(world.document == ["Hello"])
        #expect(world.host?.isTextWaiting(now: world.now) == false)
    }

    // iOS only paused the app, which then writes the text from memory. Bug: the keyboard has said that it is saved, and the
    // text goes after 10 minutes, or goes in by itself hours later.
    @Test(arguments: [(4.0, false), (30.0, false), (3 * 3_600.0, true)])
    func aPausedAppKeepsItsTextForTheSameDay(seconds: Double, isSameField: Bool) throws {
        let id = try record()
        let end = world.now + Self.day
        world.client.finish(now: world.now)
        world.runHost()
        world.host?.startedTranscribing(id, now: world.now)
        world.setSession(expiresAt: nil)
        world.losesSignals = true
        world.wait(seconds)
        #expect(world.refresh() == .soundWaiting)
        world.losesSignals = false
        #expect(world.openApp() == nil, "its own run has the sound")
        #expect(world.host?.complete(id, text: "Hello", now: world.now) == end)
        #expect(world.sounds.files.isEmpty)
        #expect(world.host?.isTextWaiting(now: world.now) == true)

        if !isSameField { world.field = UUID() }
        world.wait(11 * 60)
        world.host?.cleanUp(now: world.now)
        world.restartKeyboard()
        #expect(world.document.isEmpty)
        #expect(world.client.state == .resultWaiting(mayBeInserted: false))
        #expect(world.client.holdsDictation)
        world.tapMic()
        #expect(world.requestId == id)
        #expect(world.tapChip())
        #expect(world.document == ["Hello"])
    }

    // Bug: the app is on the screen or has a session, and is opened all the same, or asked and never answered.
    @Test func anAppThatIsThereNeedsNoLink() throws {
        let id = try record()
        world.killHost()
        world.launchHost()
        #expect(world.refresh() == .soundWaiting)
        #expect(world.client.getText(now: world.now) == .fetching)
        #expect(world.client.state == .transcribing)
        world.runHost()
        #expect(world.commands.last == .recover(requestId: id))
        #expect(world.opened.isEmpty)
        world.host?.complete(id, text: "Hello", now: world.now)
        world.refresh()
        #expect(world.document == ["Hello"])
    }

    // Bug: the app has just died, and the second step asks it to record under the old request.
    @Test func anAppThatDoesNotAnswerIsOpenedForTheText() throws {
        let id = try record()
        world.killHost()
        world.launchHost()
        world.refresh()
        world.killHost()
        #expect(world.client.getText(now: world.now) == .fetching)
        world.wait(0.45)
        world.refresh()
        #expect(world.opened.last.flatMap { HandoffLink.requestId(in: $0.url, scheme: "test") } == id)
        #expect(try world.keyboardStore.readIntent()?.desired == .finish)
        #expect(world.openApp() == .recover(requestId: id))
    }

    // Bug: behind another app and without a session, the work starts, iOS pauses the app, and the keyboard waits.
    @Test func withoutTheScreenOrASessionNothingStarts() throws {
        let id = try recordAndKill()
        launchInTheBackground()
        #expect(world.refresh() == .soundWaiting)
        _ = world.client.getText(now: world.now)
        world.runHost()
        #expect(world.commands.count == 1, "only the start of the dictation")
        #expect(world.openApp() == .recover(requestId: id))
    }

    // Bug: with the handoff switched off, "Get the text" opens the app, or does nothing at all when the user does it.
    @Test func withoutTheHandoffTheUserOpensTheApp() throws {
        let world = TwoProcesses(isHandoffEnabled: false)
        let id = try recordAndKill(in: world)
        #expect(world.client.getText(now: world.now) == .explain)
        #expect(world.client.state == .soundWaiting)
        #expect(world.client.stopped?.stage == .recording(.onlyByHand))
        #expect(world.tapMic() == .showWaiting)
        #expect(world.opened.isEmpty)
        #expect(world.openApp() == .recover(requestId: id))
        world.host?.complete(id, text: "Hello", now: world.now)
        world.showKeyboard()
        #expect(world.document == ["Hello"])
    }

    // MARK: Links

    // Bug: any app can make this one write a text, or the user's own tap is refused.
    @Test func theAppOnlyFollowsALinkForARecording() throws {
        let id = try recordAndKill()
        world.startHost()
        #expect(world.host?.isExpected(handoff: UUID(), now: world.now) == false)
        #expect(world.host?.isExpected(handoff: id, now: world.now) == true)
        world.wait(3_600)
        #expect(
            world.host?.isExpected(handoff: id, now: world.now) == true, "it does not expire like a start")
        _ = world.client.getText(now: world.now)
        #expect(!world.client.cancel(now: world.now), "X does nothing here")
        #expect(world.client.throwAway(now: world.now))
        #expect(world.host?.isExpected(handoff: id, now: world.now) == false)
    }

    // MARK: Throwing away

    // Rows 12 and 13. Bug: a recording that was thrown away comes back when the app starts, or takes the place of the
    // dictation that came after it.
    @Test(arguments: [true, false])
    func whatWasThrownAwayInTheKeyboardStaysAway(startsAgain: Bool) throws {
        let old = try recordAndKill()
        _ = world.client.getText(now: world.now)
        #expect(!world.client.cancel(now: world.now), "X does nothing here")
        #expect(world.client.throwAway(now: world.now))
        #expect(!world.refresh().isInProgress && !world.client.holdsDictation)
        if startsAgain { world.tapMic() }
        #expect((world.requestId == old) == !startsAgain)
        let command = world.openApp()
        #expect(command == (startsAgain ? .start(requestId: world.requestId!) : nil))
        #expect(world.sounds.files.isEmpty)
        world.killHost()
        #expect(world.openApp() == nil)
    }

    // Row 14. The same in the app, which cannot write the intent. Bug: the app dies before the file is gone, and the next start
    // writes the text all the same.
    @Test(arguments: [true, false])
    func whatWasThrownAwayInTheAppStaysAway(diesBeforeDeleting: Bool) throws {
        let id = try recordAndKill()
        world.canRecord = true
        world.startHost()
        world.sounds.mark(id, wasTried: true)
        #expect(world.openApp() == nil)
        #expect(world.host?.savedSound?.requestId == id)
        world.sounds.refusesToDelete = diesBeforeDeleting
        #expect(world.host?.throwAway(UUID(), now: world.now) == nil)
        #expect(world.host?.savedSound != nil, "that was another one")
        #expect(world.host?.throwAway(id, now: world.now) == nil)
        #expect(world.sounds.files.isEmpty != diesBeforeDeleting)
        world.killHost()
        world.sounds.refusesToDelete = false
        world.sounds.mark(id, wasTried: false)
        #expect(world.openApp() == nil)
        #expect(world.sounds.files.isEmpty)
        #expect(world.refresh() != .soundWaiting)
        #expect(world.document.isEmpty)
    }

    // Bug: Throw away while the text is written leaves the file, or a text that comes too late still goes in.
    @Test(arguments: [true, false])
    func throwingAwayStopsTheWork(inTheApp: Bool) throws {
        let id = try recordAndKill()
        world.openApp()
        world.refresh()
        if inTheApp {
            #expect(world.host?.throwAway(id, now: world.now) == .cancel(requestId: id))
        } else {
            #expect(world.client.throwAway(now: world.now))
            world.runHost()
            #expect(world.commands.last == .cancel(requestId: id))
            // The run has ended.
            world.host?.cleanUp(now: world.now)
        }
        #expect(world.sounds.files.isEmpty)
        world.host?.complete(id, text: "Hello", now: world.now)
        world.refresh()
        #expect(world.document.isEmpty)
        #expect(try world.keyboardStore.readResult(id) == nil)
    }

    // Row 21. Bug: the old run of a paused app reports its end late, and the recording goes while its text is written.
    @Test func theEndOfAnOldRunDoesNotTouchTheNewOne() throws {
        let id = try record()
        world.host?.startedTranscribing(id, now: world.now)
        world.host?.fail(id, error: .engineFailed, now: world.now)
        #expect(world.openApp() == .recover(requestId: id))
        world.host?.cleanUp(now: world.now)
        #expect(world.sounds.files[id] != nil)
        #expect(world.host?.status.phase == .transcribing)
        world.host?.complete(id, text: "Hello", now: world.now)
        #expect(world.sounds.files.isEmpty)
    }

    // MARK: Crashes of the app

    // Row 1. Bug: "Get the text" for a dictation in which nothing was said.
    @Test func theAppDiesBeforeTheFirstSound() throws {
        world.launchHost()
        world.showKeyboard()
        world.tapMic()
        world.runHost()
        world.killHost()
        world.wait(4)
        #expect(world.refresh() == .hostSilent)
        world.launchHost()
        #expect(world.refresh() == .failed(.hostRestarted))
    }

    // Bug: the app dies between the first sound and the word about it, and the recording is never found.
    @Test func theAppDiesBeforeItSaysThatItSaves() throws {
        world.launchHost()
        world.showKeyboard()
        world.tapMic()
        world.runHost()
        let id = try #require(world.requestId)
        world.sounds.append(id, seconds: 0.4, at: world.now)
        world.killHost()
        launchInTheBackground()
        #expect(world.refresh() == .soundWaiting)
        #expect(world.openApp() == .recover(requestId: id))
    }

    // An empty file. Bug: the user is sent to the app for nothing.
    @Test func anEmptyRecordingIsNoSpeech() throws {
        let id = try record()
        world.sounds.put(id, seconds: 0, at: world.now)
        world.killHost()
        #expect(world.openApp() == nil)
        #expect(world.sounds.files.isEmpty)
        #expect(world.refresh() == .failed(.noSpeech))
    }

    // Row 4. Bug: the user has stopped it, and hears that it stopped early.
    @Test func theAppDiesAfterTheCheckMark() throws {
        let id = try record()
        world.client.finish(now: world.now)
        world.runHost()
        world.host?.startedTranscribing(id, now: world.now)
        world.killHost()
        world.wait(4)
        #expect(world.refresh() == .soundWaiting)
        #expect(world.openApp() == .recover(requestId: id))
        world.host?.complete(id, text: "Hello", now: world.now)
        world.refresh()
        #expect(world.document == ["Hello"])
        #expect(!world.client.wasCutOff)
    }

    // Rows 5 and 6. Bug: the text is in the field, the app starts before the first unlock and cannot read what the
    // keyboard wrote, and at the next start the recording becomes the same text again.
    @Test(arguments: [true, false])
    func theAppDiesBetweenTheTextAndItsRecording(startsLocked: Bool) throws {
        let id = try record()
        world.host?.startedTranscribing(id, now: world.now)
        try world.hostStore.writeResult(ResultRecord(requestId: id, text: "Hello", completedAt: world.now))
        world.killHost()
        world.refresh()
        #expect(world.document == ["Hello"])
        world.wait(10)
        #expect(world.refresh() != .soundWaiting, "there is nothing left to get")

        let receipt = "receipts/\(id.uuidString).json"
        if startsLocked {
            for file in ["intent.json", "status.json", receipt] { try close(file, true) }
            launchInTheBackground()
            #expect(world.sounds.files[id] != nil, "cannot be read is not gone")
            #expect(try world.keyboardStore.readResult(id) != nil)
            world.killHost()
            for file in ["intent.json", "status.json", receipt] { try close(file, false) }
        }
        #expect(world.openApp() == nil)
        #expect(world.sounds.files.isEmpty)
        #expect(try world.keyboardStore.readResult(id) == nil)
        world.restartKeyboard()
        #expect(world.openApp() == nil)
        world.refresh()
        #expect(world.document == ["Hello"])
        #expect(world.client.state == .ready)
    }

    // Bug: iOS refuses to delete the recording, and its result goes all the same. The keyboard then drops the receipt, and
    // the next start writes the same text again.
    @Test func aRecordingThatStaysKeepsItsResult() throws {
        let id = try record()
        world.host?.startedTranscribing(id, now: world.now)
        world.sounds.refusesToDelete = true
        world.host?.complete(id, text: "Hello", now: world.now)
        world.refresh()
        #expect(world.document == ["Hello"])
        world.host?.cleanUp(now: world.now)
        #expect(try world.keyboardStore.readResult(id) != nil)
        world.restartKeyboard()
        world.killHost()

        world.sounds.refusesToDelete = false
        #expect(world.openApp() == nil)
        #expect(world.sounds.files.isEmpty)
        world.restartKeyboard()
        #expect(world.openApp() == nil)
        #expect(world.document == ["Hello"])
    }

    // Row 7. Bug: the text is in the field, and the next keyboard says that the app was closed before it was ready. Or the
    // home page does not say that it waits.
    @Test(arguments: [true, false])
    func theAppDiesAfterItsRecordingHasGone(isInserted: Bool) throws {
        let id = try record()
        world.host?.startedTranscribing(id, wasCutOff: true, now: world.now)
        let status = try #require(try world.keyboardStore.readStatus())
        world.host?.complete(id, text: "Hello", now: world.now)
        try world.hostStore.writeStatus(status)
        world.killHost()
        if isInserted { world.refresh() } else { world.hideKeyboard() }
        #expect(world.openApp() == nil)
        #expect(world.host?.isTextWaiting(now: world.now) == !isInserted)
        #expect(world.host?.status.savesSound == nil)
        world.killHost()
        world.launchHost()
        world.restartKeyboard()
        #expect(world.client.state == .ready)
        #expect(world.document == ["Hello"])
    }

    // Row 5 without a keyboard. Bug: the text expires after 10 minutes, and its recording is deleted because of it.
    @Test func aTextThatNobodyHasSeenLastsAsLongAsItsRecording() throws {
        let id = try record()
        let end = world.now + Self.day
        world.hideKeyboard()
        try world.hostStore.writeResult(ResultRecord(requestId: id, text: "Hello", completedAt: world.now))
        world.killHost()
        world.wait(3 * 3_600)
        #expect(world.openApp() == nil, "it is not written twice")
        #expect(world.sounds.files.isEmpty)
        #expect(try world.keyboardStore.readResult(id)?.expiresAt == end)
        world.restartKeyboard()
        #expect(world.client.state == .resultWaiting(mayBeInserted: false))
        #expect(world.tapChip())
        #expect(world.document == ["Hello"])
    }

    // The same on a full iPhone. Bug: the text is lost with its recording.
    @Test func aTextThatCannotBeKeptKeepsItsRecording() throws {
        let id = try record()
        world.hideKeyboard()
        try world.hostStore.writeResult(ResultRecord(requestId: id, text: "Hello", completedAt: world.now))
        world.killHost()
        world.wait(3 * 3_600)
        let results = world.directory.appending(path: "ipc/results").path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: results)
        world.openApp()
        #expect(world.sounds.files[id] != nil)
        #expect(try world.keyboardStore.readResult(id) != nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: results)
        world.host?.cleanUp(now: world.now)
        #expect(world.sounds.files.isEmpty)
        #expect(try world.keyboardStore.readResult(id)?.keepUntil != nil)
    }

    // Row 8. Bug: a recording that ends the app ends it at every start.
    @Test func aCrashWhileTheTextIsWrittenIsNotRepeated() throws {
        let id = try recordAndKill()
        #expect(world.openApp() == .recover(requestId: id))
        world.sounds.mark(id, wasTried: true)
        for _ in 0..<2 {
            world.killHost()
            world.wait(4)
            #expect(world.refresh() == .soundWaiting)
            #expect(world.openApp() == nil)
            #expect(world.host?.savedSound?.requestId == id)
        }
        // The user can still ask for it, in the keyboard and in the app.
        #expect(world.client.getText(now: world.now) == .fetching)
        world.runHost()
        #expect(world.commands.last == .recover(requestId: id))
        world.killHost()
        #expect(world.openApp() == nil)
        #expect(world.host?.recoverSavedSound(isAsked: true, now: world.now) == .recover(requestId: id))
    }

    // iOS warns the app before it ends it. Bug: the keyboard needs seconds for what it can know at once.
    @Test func anAppThatIsEndedSaysSo() throws {
        let id = try record()
        world.host?.terminate(now: world.now)
        #expect(world.refresh() == .soundWaiting)
        world.killHost()
        #expect(world.openApp() == .recover(requestId: id))
    }

    // Rows 15 and 19. Bug: iOS starts the app before the first unlock. It writes a new status over the one that it cannot
    // read, the keyboard forgets the recording, and the next tap on the microphone replaces it.
    @Test func aStatusThatCannotBeReadIsNotReplaced() throws {
        let id = try record()
        world.killHost()
        for file in ["intent.json", "status.json"] { try close(file, true) }
        launchInTheBackground()
        #expect(world.sounds.files[id] != nil)
        for file in ["intent.json", "status.json"] { try close(file, false) }
        world.wait(4)
        world.restartKeyboard()
        world.wait(4)
        #expect(world.refresh() == .soundWaiting)
        #expect(world.tapMic() == .showWaiting)
        #expect(isLink(world.client.getText(now: world.now), to: id))
        #expect(world.openApp() == .recover(requestId: id))
        #expect(world.host?.status.setup == .ready, "what the old process knew is still there")
    }

    // Bug: a damaged status hides the recording for ever.
    @Test func aDamagedStatusDoesNotHideTheRecording() throws {
        let id = try record()
        world.killHost()
        try Data("{".utf8).write(to: world.directory.appending(path: "ipc/status.json"))
        launchInTheBackground()
        #expect(world.refresh() == .soundWaiting)
        #expect(world.openApp() == .recover(requestId: id))
    }

    // MARK: Crashes of the keyboard

    // Rows 9 and 10. Bug: a new keyboard process waits for an answer that nobody will give.
    @Test func theKeyboardDiesAfterItAsked() throws {
        let id = try recordAndKill()
        launchInTheBackground()
        _ = world.client.getText(now: world.now)
        world.wait(5)
        world.restartKeyboard()
        #expect(world.client.state == .soundWaiting)
        #expect(world.openApp() == .recover(requestId: id), "the user opens the app by hand")
        world.restartKeyboard()
        #expect(world.client.state == .transcribing)
    }

    // Row 11. Bug: the text went in, and the recording brings it back.
    @Test func theKeyboardDiesWhileItInserts() throws {
        let id = try recordAndKill()
        world.openApp()
        world.sounds.refusesToDelete = true
        world.host?.complete(id, text: "Hello", now: world.now)
        world.refresh(crashingAt: .afterInserting)
        #expect(world.client.state == .resultWaiting(mayBeInserted: true))
        world.sounds.refusesToDelete = false
        world.killHost()
        #expect(world.openApp() == nil)
        #expect(world.sounds.files.isEmpty)
        #expect(try world.keyboardStore.readResult(id) != nil, "only the user can tell")
        #expect(world.document == ["Hello"])
        // Bug: without a way to say "it is there", the microphone does nothing for a day.
        #expect(world.tapMic() == .showWaiting)
        #expect(world.client.throwAway(now: world.now))
        world.tapMic()
        #expect(world.requestId != id)
    }

    // MARK: Failures

    // Bug: a failure deletes the recording, or the keyboard offers one that has no words. Or it asks an app that is there
    // again and again, and nobody says that the model is missing.
    @Test(arguments: [
        (StatusRecord.Failure.modelMissing, true), (.engineFailed, true), (.outOfMemory, true),
        (.microphoneDenied, true), (.noSpeech, false), (.interrupted, false),
    ])
    func aFailureKeepsTheRecording(failure: StatusRecord.Failure, isKept: Bool) throws {
        let id = try recordAndKill()
        #expect(world.openApp() == .recover(requestId: id))
        world.host?.fail(id, error: failure, now: world.now)
        #expect(world.sounds.files.isEmpty != isKept)
        #expect(world.refresh() == (isKept ? .soundWaiting : .failed(failure)))
        #expect((world.host?.savedSound != nil) == isKept)
        guard isKept else { return }
        #expect(isLink(world.client.getText(now: world.now), to: id), "the app says why")
        #expect(world.host?.isExpected(handoff: id, now: world.now) == true)
        // Also a text right after the last word is kept, because the keyboard has already said that it is saved.
        world.sounds.put(id, seconds: 3, at: world.now)
        world.runHost()
        #expect(world.commands.last == .recover(requestId: id))
        #expect(world.host?.complete(id, text: "Hello", now: world.now) == world.now + Self.day)
        world.refresh()
        #expect(world.document == ["Hello"])
    }

    // Row 18. Bug: there is no room for the text, and the recording goes although nobody has the text.
    @Test func aTextThatCannotBeWrittenKeepsTheRecording() throws {
        let id = try recordAndKill()
        world.openApp()
        let folder = world.directory.appending(path: "ipc")
        try Data().write(to: folder.appending(path: "results"))
        #expect(world.host?.complete(id, text: "Hello", now: world.now) == nil)
        #expect(world.sounds.files[id] != nil)
        #expect(world.refresh() == .soundWaiting)
        try FileManager.default.removeItem(at: folder.appending(path: "results"))
        _ = world.client.getText(now: world.now)
        world.runHost()
        world.host?.complete(id, text: "Hello", now: world.now)
        world.refresh()
        #expect(world.document == ["Hello"])
    }

    // Row 16. Bug: "Get the text" for a recording that never fitted on the iPhone.
    @Test func aFullIPhoneSavesNothing() throws {
        let id = try record()
        world.sounds.put(id, seconds: 0, at: world.now)
        try world.sounds.delete(id)
        world.host?.publish(savesSound: nil, for: id, now: world.now)
        world.killHost()
        world.wait(4)
        #expect(world.refresh() == .hostSilent)
        #expect(world.openApp() == nil)
    }

    // The same, but the full disk did not take the status either. Bug: the status promises a file that is not there, or
    // hides one that is.
    @Test func theFilesKnowBetterThanTheStatus() throws {
        let id = try record()
        try world.sounds.delete(id)
        world.killHost()
        launchInTheBackground()
        #expect(world.host?.status.savesSound == nil)
        #expect(world.refresh() == .failed(.hostRestarted))
    }

    // Row 17. Bug: a text that ends in the middle, and nobody says why.
    @Test func onlyTheBeginningIsSaved() throws {
        let id = try record()
        world.host?.publish(savesSound: false, for: id, now: world.now)
        world.client.finish(now: world.now)
        world.runHost()
        world.host?.startedTranscribing(id, now: world.now)
        world.killHost()
        world.wait(4)
        #expect(world.refresh() == .soundWaiting)
        #expect(world.openApp() == .recover(requestId: id))
        #expect(world.host?.status.savesSound == false)
        world.host?.complete(id, text: "The beginning", now: world.now)
        world.refresh()
        #expect(world.document == ["The beginning"])
        #expect(world.client.wasCutOff)
    }

    // MARK: The end of the day

    // Bug: sound and text last a day each, or the text gets none because the day was nearly over.
    @Test(arguments: [true, false])
    func soundAndTextShareOneDay(isOnlyPaused: Bool) throws {
        let id = try record()
        let end = world.now + Self.day
        if !isOnlyPaused { world.killHost() }
        world.wait(23 * 3_600)
        if isOnlyPaused {
            // Its run notices the cut only now.
            world.host?.startedTranscribing(id, wasCutOff: true, now: world.now)
        } else {
            #expect(world.openApp() == .recover(requestId: id))
        }
        #expect(world.host?.complete(id, text: "Hello", now: world.now) == end)
        world.restartKeyboard()
        #expect(world.client.state == .resultWaiting(mayBeInserted: false))
        world.wait(3_600)
        world.host?.cleanUp(now: world.now)
        #expect(try world.keyboardStore.readResult(id) == nil)
    }

    // Bug: the recording stays for ever, or the keyboard goes on to offer it.
    @Test func afterADayTheRecordingIsGone() throws {
        _ = try recordAndKill()
        world.hideKeyboard()
        world.wait(Self.day)
        world.restartKeyboard()
        world.wait(4)
        #expect(world.refresh() != .soundWaiting, "also if the app never runs again")
        #expect(!world.client.holdsDictation)
        #expect(world.openApp() == nil)
        #expect(world.sounds.files.isEmpty)
        #expect(world.refresh() == .failed(.hostRestarted))
        #expect(world.client.stopped == nil, "nobody wants to hear of it a day later")
    }

    // Row 20. Bug: a clock that was set back gives the recording more than a day.
    @Test func aRecordingFromTheFutureStartsItsDayNow() throws {
        let id = try recordAndKill()
        world.wait(-30 * Self.day)
        launchInTheBackground()
        #expect(world.sounds.files[id]?.changedAt == world.now)
        world.wait(Self.day)
        world.host?.cleanUp(now: world.now)
        #expect(world.sounds.files.isEmpty)
    }

    // Bug: a folder that cannot be listed looks empty, and a text goes before its recording.
    @Test func withoutTheListNothingIsDeleted() throws {
        let id = try record()
        try world.hostStore.writeResult(ResultRecord(requestId: id, text: "Hello", completedAt: world.now))
        world.sounds.cannotBeListed = true
        world.killHost()
        world.wait(3_600)
        launchInTheBackground()
        #expect(try world.keyboardStore.readResult(id) != nil)
        #expect(world.host?.status.savesSound == true)
        world.sounds.cannotBeListed = false
        world.host?.cleanUp(now: world.now)
        #expect(world.sounds.files.isEmpty)
        #expect(try world.keyboardStore.readResult(id)?.keepUntil != nil)
    }
}
