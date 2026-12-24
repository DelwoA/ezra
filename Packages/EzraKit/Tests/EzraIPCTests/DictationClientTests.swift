import Foundation
import Testing

@testable import EzraIPC

@Suite struct DictationFlowTests {
    private let world = TwoProcesses()

    @Test func aWarmDictationGoesThroughEveryStep() throws {
        world.launchHost()
        world.showKeyboard()
        #expect(world.client.state == .ready)

        #expect(world.tapMic() == .started)
        #expect(world.client.state == .preparing, "the keyboard reacts before the host does")
        world.runHost()
        let id = try #require(world.requestId)
        #expect(world.commands == [.start(requestId: id)])

        world.host?.startedRecording(id, savesSound: nil, now: world.now)
        #expect(world.refresh() == .recording(since: world.now))

        #expect(world.tapMic() == .stopped)
        #expect(world.client.state == .transcribing)
        world.runHost()
        #expect(world.commands.last == .finish(requestId: id))

        world.finishRecording(text: "Hello")
        #expect(world.refresh() == .ready)
        #expect(world.document == ["Hello"])
        #expect(world.opened.isEmpty)
    }

    @Test func deliveredTextIsDeletedByTheHost() throws {
        world.launchHost()
        world.showKeyboard()
        world.startRecording()
        world.finishRecording()
        let id = try #require(world.requestId)
        #expect(try world.keyboardStore.readResult(id) != nil)
        world.refresh()
        world.runHost()
        #expect(try world.keyboardStore.readResult(id) == nil)
        world.restartKeyboard()
        #expect(try world.keyboardStore.readReceipt(id) == nil, "the receipt goes after its result")
        #expect(world.document == ["Hello"])
    }

    @Test func aHandoffStartsInTheApp() throws {
        world.launchHost()
        world.killHost()
        world.showKeyboard()
        #expect(world.client.state == .sessionOff)
        let action = world.tapMic()
        let id = try #require(world.requestId)
        guard case .open(let link) = action else { return #expect(Bool(false), "got \(action)") }
        #expect(HandoffLink.requestId(in: link.url, scheme: "test") == id)

        world.wait(20)
        world.launchHost()
        #expect(world.host?.isExpected(handoff: id, now: world.now) == true)
        world.readIntent()
        #expect(world.commands == [.start(requestId: id)])
        world.finishRecording()
        world.restartKeyboard()
        #expect(world.document == ["Hello"])
    }

    @Test func aHostThatDiedAMomentAgoIsReplacedByTheHandoff() throws {
        world.launchHost()
        world.showKeyboard()
        world.killHost()
        #expect(world.tapMic() == .started)
        world.wait(0.3)
        world.refresh()
        #expect(world.opened.isEmpty, "the host still has time to answer")
        world.wait(0.15)
        #expect(world.refresh() == .preparing)
        #expect(world.opened.count == 1)
        world.wait(1)
        world.refresh()
        #expect(world.opened.count == 1, "the app is opened once")

        let intent = try #require(try world.keyboardStore.readIntent())
        #expect(intent.expiresAt.timeIntervalSince(intent.createdAt) == 60)
        #expect(HandoffLink.requestId(in: world.opened[0].url, scheme: "test") == intent.requestId)
    }

    @Test func aSlowHostDoesNotRecordTwice() {
        world.launchHost()
        world.showKeyboard()
        world.tapMic()
        world.readIntent()
        world.host?.startedRecording(world.requestId!, savesSound: nil, now: world.now)
        // The keyboard asks again because it has not looked at the answer yet.
        world.wait(0.5)
        world.runHost()
        world.readIntent()
        world.refresh()
        #expect(world.commands.count == 1)
        #expect(world.opened.isEmpty)
    }

    /// The host records, but the keyboard misses its answer and sends the same request again.
    private func repeatARequestThatIsRecorded() throws -> IntentRecord {
        world.launchHost()
        world.showKeyboard()
        let beforeTheAnswer = try #require(try world.hostStore.readStatus())
        world.tapMic()
        world.runHost()
        world.host?.startedRecording(
            try #require(world.requestId), savesSound: nil, now: world.now)
        let answer = try #require(world.host?.status)
        try world.hostStore.writeStatus(beforeTheAnswer)
        world.wait(0.45)
        world.refresh()
        try world.hostStore.writeStatus(answer)
        #expect(world.opened.count == 1)
        let repeated = try #require(try world.keyboardStore.readIntent())
        #expect(repeated.requestId == answer.requestId)
        #expect(repeated.desired == .record)
        #expect(repeated.seq == 2)
        return repeated
    }

    @Test func aRepeatedRequestDoesNotRecordTwice() throws {
        let repeated = try repeatARequestThatIsRecorded()
        world.runHost()
        world.readIntent()
        #expect(world.commands == [.start(requestId: repeated.requestId)], "the recording goes on")
        #expect(world.host?.status.acknowledges(repeated) == true)
        world.finishRecording()
        world.refresh()
        #expect(world.document == ["Hello"])
    }

    @Test func aRepeatedRequestDoesNotRecordAfterACrash() throws {
        let repeated = try repeatARequestThatIsRecorded()
        world.killHost()
        world.launchHost()
        world.readIntent()
        #expect(world.commands == [.start(requestId: repeated.requestId)], "only the start before the crash")
        #expect(world.refresh() == .failed(.hostRestarted))
    }

    @Test func cancellingDiscardsTheDictation() throws {
        world.launchHost()
        world.showKeyboard()
        world.startRecording()
        let id = try #require(world.requestId)
        #expect(world.client.cancel(now: world.now))
        #expect(world.client.state == .ready)
        world.runHost()
        #expect(world.commands.last == .cancel(requestId: id))
        world.finishRecording()
        world.refresh()
        #expect(world.document.isEmpty, "a result that arrives after the cancel is not used")
        #expect(try world.keyboardStore.readResult(id) == nil)
    }

    @Test func cancellingAfterTheResultWasWrittenStillDiscardsIt() throws {
        world.launchHost()
        world.showKeyboard()
        world.startRecording()
        world.finishRecording()
        // The keyboard has not seen the result when the user cancels.
        #expect(world.client.cancel(now: world.now))
        world.refresh()
        #expect(world.document.isEmpty)
        world.runHost()
        #expect(try world.keyboardStore.readResult(world.requestId!) == nil)
    }

    @Test func tappingWhilePreparingCancels() {
        world.launchHost()
        world.showKeyboard()
        world.tapMic()
        #expect(world.tapMic() == .cancelled)
        world.runHost()
        #expect(world.commands.isEmpty, "the host only ever sees the cancel")
        #expect(world.refresh() == .ready)
    }

    @Test func theMicDoesNothingWhileTranscribing() {
        world.launchHost()
        world.showKeyboard()
        world.startRecording()
        world.host?.startedTranscribing(world.requestId!, now: world.now)
        world.refresh()
        #expect(world.tapMic() == .explain)
        #expect(world.refresh() == .transcribing)
    }

    @Test(arguments: [StatusRecord.Setup.needsMicrophone, .needsModel])
    func unfinishedSetupIsShown(setup: StatusRecord.Setup) {
        world.launchHost(setup: setup)
        world.showKeyboard()
        #expect(world.client.state == .needsSetup(setup))
        guard case .open = world.tapMic() else {
            return #expect(Bool(false), "the app shows what is missing")
        }
    }

    @Test func anAppThatNeverRanNeedsSetup() {
        world.showKeyboard()
        #expect(world.client.state == .needsSetup(nil))
    }

    @Test func aFailureStaysUntilItIsDismissed() throws {
        world.launchHost()
        world.showKeyboard()
        world.startRecording()
        world.host?.fail(world.requestId!, error: .noSpeech, now: world.now)
        #expect(world.refresh() == .failed(.noSpeech))
        world.client.dismissFailure(now: world.now)
        #expect(world.refresh() == .ready)
        world.restartKeyboard()
        #expect(world.client.state == .ready, "a new process does not show it again")
        world.startRecording()
        world.host?.fail(world.requestId!, error: .interrupted, now: world.now)
        #expect(world.refresh() == .failed(.interrupted), "the next failure is shown")
    }

    @Test func aKeyboardThatCannotWriteExplainsInsteadOfRecording() throws {
        world.launchHost()
        world.showKeyboard()
        let folder = world.directory.appending(path: "ipc").path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder) }
        #expect(world.tapMic() == .explain)
        #expect(world.client.state == .ready)
    }
}

/// The table in section 5.5 of the architecture document, one test per row and variant.
@Suite struct CrashTests {
    private let world = TwoProcesses()

    private func record() {
        world.launchHost()
        world.showKeyboard()
        world.startRecording()
    }

    // MARK: Lost notifications

    @Test func lostSignalsOnlyDelayTheResult() {
        record()
        world.losesSignals = true
        world.finishRecording()
        world.wait(5)
        world.refresh()
        world.refresh()
        #expect(world.document == ["Hello"])
    }

    @Test func aLostStartSignalLeadsToTheHandoff() {
        world.launchHost()
        world.showKeyboard()
        world.losesSignals = true
        world.tapMic()
        world.runHost()
        world.wait(0.45)
        world.refresh()
        #expect(world.opened.count == 1)
        // The link makes the host read the files.
        world.readIntent()
        world.readIntent()
        #expect(world.commands.count == 1)
    }

    @Test func repeatedSignalsStartOneRecording() {
        world.launchHost()
        world.showKeyboard()
        world.tapMic()
        for _ in 0..<5 { world.readIntent() }
        #expect(world.commands.count == 1)
    }

    // MARK: The host dies

    @Test(arguments: [false, true])
    func theKeyboardReportsAClosedHost(whileTranscribing: Bool) {
        record()
        if whileTranscribing { world.host?.startedTranscribing(world.requestId!, now: world.now) }
        world.refresh()
        world.killHost()
        world.wait(3)
        #expect(world.refresh().isInProgress, "three seconds of silence can still be a lost signal")
        world.wait(1)
        #expect(world.refresh() == .hostSilent)
        guard case .open = world.tapMic() else {
            return #expect(Bool(false), "a new dictation opens the app")
        }
    }

    /// iOS paused the app because the user went back too early. Opening it again finishes the work.
    @Test func aPausedHostCanStillDeliver() {
        record()
        world.host?.startedTranscribing(world.requestId!, now: world.now)
        world.losesSignals = true
        world.wait(5)
        world.restartKeyboard()
        world.wait(5)
        #expect(world.refresh() == .hostSilent)
        world.wait(30)
        world.finishRecording()
        world.restartKeyboard()
        #expect(world.document == ["Hello"])
    }

    @Test func aLivingHostIsNeverReportedAsClosed() {
        record()
        for _ in 0..<20 {
            world.wait(0.5)
            #expect(world.refresh().isInProgress)
            world.runHost()
        }
    }

    @Test func aHostThatStartsAgainFailsItsOldRequest() {
        record()
        world.killHost()
        world.wait(1)
        world.launchHost()
        #expect(world.refresh() == .failed(.hostRestarted))
        // Whatever the new process does with the old request, nothing is inserted.
        world.finishRecording()
        world.readIntent()
        world.refresh()
        #expect(world.document.isEmpty)
        #expect(world.commands.count == 1, "the old request is not recorded again")
    }

    @Test func aHostThatWakesLateDoesNotRecord() {
        world.launchHost()
        world.showKeyboard()
        world.tapMic()
        world.wait(2)
        world.readIntent()
        #expect(world.commands.isEmpty)
    }

    @Test func aHostThatCannotRecordStaysSilent() {
        world.launchHost()
        world.showKeyboard()
        world.canRecord = false
        world.tapMic()
        world.readIntent()
        #expect(world.commands.isEmpty)
        world.wait(0.45)
        world.refresh()
        #expect(world.opened.count == 1, "the handoff brings the app to the foreground")
        world.canRecord = true
        world.readIntent()
        #expect(world.commands.count == 1)
    }

    // MARK: The keyboard dies

    @Test func aKeyboardThatDiedBeforeClaimingInsertsLater() {
        record()
        world.finishRecording()
        world.restartKeyboard()
        #expect(world.document == ["Hello"])
    }

    @Test func anotherFieldGetsTheChip() {
        record()
        world.field = UUID()
        world.finishRecording()
        world.restartKeyboard()
        #expect(world.client.state == .resultWaiting(mayBeInserted: false))
        #expect(world.document.isEmpty)
        #expect(world.tapChip())
        #expect(world.document == ["Hello"])
        #expect(!world.tapChip(), "the chip works once")
        world.restartKeyboard()
        #expect(world.client.state == .ready)
        #expect(world.document == ["Hello"])
    }

    @Test func anUnknownFieldWaitsForAKnownOne() {
        record()
        let field = world.field
        world.finishRecording()
        world.field = nil
        world.refresh()
        #expect(world.document.isEmpty)
        world.field = field
        world.refresh()
        #expect(world.document == ["Hello"])
    }

    @Test func twoUnknownFieldsAreNotTheSameField() {
        world.field = nil
        record()
        world.finishRecording()
        world.refresh()
        #expect(world.document.isEmpty)
        #expect(world.client.state == .resultWaiting(mayBeInserted: false))
    }

    @Test(arguments: [TwoProcesses.CrashPoint.beforeInserting, .afterInserting])
    func aCrashDuringInsertionLeavesTheChoiceToTheUser(point: TwoProcesses.CrashPoint) {
        record()
        world.finishRecording()
        world.refresh(crashingAt: point)
        let typed = world.document
        #expect(typed.count == (point == .afterInserting ? 1 : 0))
        #expect(world.client.state == .resultWaiting(mayBeInserted: true))
        world.refresh()
        world.restartKeyboard()
        #expect(world.document == typed, "nothing is inserted without the user")
        #expect(world.tapChip())
        world.restartKeyboard()
        #expect(world.document.count == typed.count + 1)
        #expect(world.client.state == .ready)
    }

    @Test func aDeliveredResultIsNeverOfferedAgain() {
        record()
        world.finishRecording()
        world.refresh()
        // The host has not deleted the result yet.
        world.restartKeyboard()
        world.field = UUID()
        world.restartKeyboard()
        #expect(world.client.state == .ready)
        #expect(!world.tapChip())
        #expect(world.document == ["Hello"])
    }

    @Test func anUnreadableReceiptCountsAsPossiblyInserted() throws {
        record()
        world.finishRecording()
        let folder = world.directory.appending(path: "ipc/receipts")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: folder.appending(path: "\(world.requestId!.uuidString).json"))
        world.refresh()
        #expect(world.document.isEmpty)
        #expect(world.client.state == .resultWaiting(mayBeInserted: true))
    }

    @Test func aResultThatCannotBeClaimedIsNotInserted() throws {
        record()
        world.finishRecording()
        // A file where the receipts folder belongs stands for a disk that refuses writes.
        try Data().write(to: world.directory.appending(path: "ipc/receipts"))
        world.refresh()
        // Receipts cannot be read either, so nothing rules out an earlier insertion.
        #expect(world.client.state == .resultWaiting(mayBeInserted: true))
        #expect(!world.tapChip())
        #expect(world.document.isEmpty)
    }

    // MARK: Old and replaced requests

    @Test func aResultExpires() {
        record()
        world.finishRecording()
        world.wait(ResultRecord.lifetime)
        world.restartKeyboard()
        #expect(world.document.isEmpty)
        #expect(world.client.state == .ready)
    }

    @Test func aNewRequestReplacesTheOldOne() throws {
        record()
        let first = try #require(world.requestId)
        world.client.cancel(now: world.now)
        // The host sees only the newest intent.
        world.tapMic()
        world.runHost()
        let second = try #require(world.requestId)
        #expect(world.commands.last == .start(requestId: second))
        world.host?.complete(first, text: "Old", now: world.now)
        world.refresh()
        #expect(world.document.isEmpty, "the first dictation has no result any more")
        world.host?.complete(second, text: "New", now: world.now)
        world.refresh()
        #expect(world.document == ["New"])
    }

    @Test func aQuickStopReportsNoSpeech() throws {
        world.launchHost()
        world.showKeyboard()
        let id = UUID()
        try world.keyboardStore.writeIntent(
            IntentRecord(
                requestId: id, seq: 2, desired: .finish, createdAt: world.now,
                expiresAt: world.now))
        world.readIntent()
        #expect(world.commands.isEmpty)
        #expect(world.refresh() == .failed(.noSpeech))
    }

    @Test func filesFromAnotherVersionAreIgnored() throws {
        record()
        let url = world.directory.appending(path: "ipc/status.json")
        try Data(#"{"v": 99}"#.utf8).write(to: url)
        world.wait(3)
        #expect(world.refresh() == .needsSetup(nil))
        #expect(world.document.isEmpty)
    }
}

@Suite struct HandoffFlagTests {
    /// Walks through every state with every action. With the flag off, no step may produce a link.
    @Test func nothingOpensTheAppWhenTheFlagIsOff() throws {
        var reached: Set<String> = []
        for setup in [StatusRecord.Setup?.none, .needsMicrophone, .needsModel, .ready] {
            for isHostAlive in [true, false] {
                // The last one again, with a recording that outlives the app.
                for step in 0..<10 {
                    let world = TwoProcesses(isHandoffEnabled: false)
                    if let setup { world.launchHost(setup: setup) }
                    world.showKeyboard()
                    if step > 0, setup == .ready { bring(world, toStep: step) }
                    if !isHostAlive { world.killHost() }
                    world.restartKeyboard()
                    reached.insert(name(of: world.client.state))
                    for _ in 0..<3 {
                        let getText = world.client.getText(now: world.now)
                        let mic = world.tapMic()
                        world.client.putAside(now: world.now)
                        for case .open in [getText, mic, world.client.getText(now: world.now)] {
                            Issue.record("opened from \(world.client.state)")
                        }
                        world.runHost()
                        world.wait(0.5)
                        world.refresh()
                        reached.insert(name(of: world.client.state))
                        world.wait(5)
                        world.refresh()
                    }
                    #expect(world.opened.isEmpty)
                }
            }
        }
        #expect(
            reached == [
                "needsSetup", "sessionOff", "ready", "preparing", "recording", "stopped",
                "transcribing", "resultWaiting", "soundWaiting", "hostSilent", "failed",
            ], "the walk must reach every state")
    }

    private func bring(_ world: TwoProcesses, toStep step: Int) {
        if step >= 1 { world.tapMic() }
        if step >= 2 { world.runHost() }
        guard step >= 3, let id = world.requestId else { return }
        world.host?.startedRecording(id, savesSound: step == 8 ? true : nil, now: world.now)
        world.say("Draft")
        switch step {
        case 4: world.host?.startedTranscribing(id, now: world.now)
        case 5: world.host?.fail(id, error: .noSpeech, now: world.now)
        case 6:
            world.finishRecording()
            world.field = UUID()
        case 7:
            world.cutOffRecording()
            world.wait(40 * 60)
        case 9:
            world.hear()
            world.wait(2)
        default: break
        }
    }

    private func name(of state: DictationClient.State) -> String {
        String(String(describing: state).prefix { $0.isLetter })
    }

    @Test func aDeadHostLeavesTheKeyboardUsable() {
        let world = TwoProcesses(isHandoffEnabled: false)
        world.launchHost()
        world.showKeyboard()
        world.killHost()
        world.tapMic()
        world.wait(0.45)
        #expect(world.refresh() == .sessionOff)
        #expect(world.tapMic() == .explain)
    }

    @Test func linksCannotBeMadeWhileTheFlagIsOff() {
        #expect(HandoffLink(requestId: UUID(), scheme: "test", isEnabled: false) == nil)
        #expect(HandoffLink(page: .setup, scheme: "test", isEnabled: false) == nil)
        #expect(TwoProcesses(isHandoffEnabled: false).client.link(to: .models) == nil)
    }

    @Test func theAppOnlyFollowsTheCurrentRequest() throws {
        let world = TwoProcesses()
        world.launchHost()
        world.killHost()
        world.showKeyboard()
        let tappedAt = world.now
        world.tapMic()
        world.wait(5)
        world.launchHost()
        let id = try #require(world.requestId)
        #expect(world.host?.isExpected(handoff: UUID(), now: world.now) == false)
        #expect(world.host?.isExpected(handoff: id, now: world.now) == true)
        // The app compares this with the moment it came to the screen.
        #expect(world.host?.dateOfExpected(handoff: id, now: world.now) == tappedAt)
        world.wait(60)
        #expect(world.host?.isExpected(handoff: id, now: world.now) == false)
        #expect(world.host?.dateOfExpected(handoff: id, now: world.now) == nil)
    }

    @Test(
        arguments: [
            ("test://dictate?id=E621E1F8-C36C-495A-93FC-0C247A3E6E5F", true),
            ("TEST://dictate?id=e621e1f8-c36c-495a-93fc-0c247a3e6e5f", true),
            ("other://dictate?id=E621E1F8-C36C-495A-93FC-0C247A3E6E5F", false),
            ("test://settings?id=E621E1F8-C36C-495A-93FC-0C247A3E6E5F", false),
            ("test://dictate?id=1", false),
            ("test://dictate", false),
        ])
    func readsOnlyItsOwnLinks(link: String, isValid: Bool) throws {
        let id = HandoffLink.requestId(in: try #require(URL(string: link)), scheme: "test")
        #expect(id == (isValid ? UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F") : nil))
    }

    @Test(arguments: [AppPage.setup, .models, .customize, .glossary, .clipboard])
    func aPageLinkOpensItsPageAndStartsNothing(page: AppPage) throws {
        let link = try #require(TwoProcesses().client.link(to: page))
        #expect(HandoffLink.page(in: link.url, scheme: "test") == page)
        #expect(HandoffLink.page(in: link.url, scheme: "other") == nil)
        #expect(HandoffLink.requestId(in: link.url, scheme: "test") == nil)
        let unknown = try #require(URL(string: "test://open?page=else"))
        #expect(HandoffLink.page(in: unknown, scheme: "test") == nil)
    }

    // Bug: a message that names the app does not open it, or one that the app cannot solve does.
    @Test(
        arguments: [
            (.needsSetup(nil), .setup),
            (.needsSetup(.needsMicrophone), .setup),
            (.needsSetup(.needsModel), .models),
            (.failed(.modelMissing), .models),
            (.failed(.outOfMemory), .models),
            (.failed(.interrupted), nil),
            (.soundWaiting, nil),
            (.hostSilent, nil),
            (.sessionOff, nil),
        ] as [(DictationClient.State, AppPage?)])
    func aStateLeadsToThePageThatSolvesIt(state: DictationClient.State, page: AppPage?) {
        #expect(state.page == page)
    }

    @Test func aRefusedHandoffEndsTheRequest() {
        let world = TwoProcesses()
        world.launchHost()
        world.killHost()
        world.showKeyboard()
        world.tapMic()
        world.client.handoffFailed(now: world.now)
        #expect(world.refresh() == .sessionOff)
        world.launchHost()
        world.readIntent()
        #expect(world.commands.isEmpty, "the host must not start later")
    }
}
