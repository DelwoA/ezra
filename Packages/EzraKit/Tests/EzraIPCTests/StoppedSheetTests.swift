import Foundation
import Testing

@testable import EzraIPC

/// What the sheet of a stopped dictation shows, and what a tap on it does.
@Suite struct StoppedSheetTests {
    typealias Sheet = StoppedSheet
    typealias Stage = StoppedDictation.Stage

    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let recording = DictationClient.State.recording(since: Date(timeIntervalSinceReferenceDate: 0))

    private static let stages: [Stage] = [
        .writing, .recording(.ask), .recording(.openApp), .recording(.onlyByHand), .recording(.needsModel),
        .lost,
        .text(mayBeInserted: false), .text(mayBeInserted: true),
    ]

    private func opened(_ stage: Stage, isAfterMicrophone: Bool = false) -> OpenSheet {
        let sheet = OpenSheet()
        sheet.open(
            StoppedDictation(requestId: UUID(), stage: stage, length: 42),
            isAfterMicrophone: isAfterMicrophone, now: start)
        return sheet
    }

    // MARK: Without a microphone

    private static let noMicrophone: [StatusRecord.Failure] = [
        .microphoneDenied, .microphoneInUse, .microphoneBlocked, .microphoneSilent,
    ]

    // Bug: the sheet closes without a word, or stays when the next dictation has started.
    @Test(arguments: noMicrophone)
    func withoutAMicrophoneTheSheetSaysWhy(failure: StatusRecord.Failure) throws {
        let sheet = OpenSheet()
        #expect(!sheet.follow(.preparing, nil, now: start))
        #expect(sheet.page == nil)
        #expect(!sheet.follow(.failed(failure), nil, now: start + 1), "nobody spoke, so there is no alarm")
        let page = try #require(sheet.page)
        #expect(page.title == .notRecording)
        #expect(page.fact == .noMicrophone(failure))
        #expect(page.dock == .failed)
        #expect(page.errand == nil)
        // The files are read again and again.
        #expect(!sheet.follow(.failed(failure), nil, now: start + 2))
        #expect(sheet.page == page)
        #expect(sheet.tap(.main, now: start + 3) == .startAgain)
        #expect(!sheet.follow(.preparing, nil, now: start + 3))
        #expect(sheet.page == nil)
    }

    // Bug: a sheet in front of the keys each time the keyboard opens, for a call that is long over. Or one for a failure
    // that has a message above the keys.
    @Test(arguments: noMicrophone + [.noSpeech, .interrupted, .engineFailed])
    func anOldFailureOrAnotherOneOpensNoSheet(failure: StatusRecord.Failure) {
        let sheet = OpenSheet()
        sheet.appear()
        _ = sheet.follow(.failed(failure), nil, now: start)
        #expect(sheet.page == nil)
        guard !failure.isOfMicrophone else { return }
        _ = sheet.follow(.preparing, nil, now: start)
        _ = sheet.follow(.failed(failure), nil, now: start + 1)
        #expect(sheet.page == nil)
    }

    // MARK: Which page

    // Bug: a case without words, a promise that nobody can keep, or a button that is not there when it is needed.
    @Test(
        arguments: [
            (.writing, false, .recordingStopped, .saved(length: 42, isLast: false), .writing),
            (.writing, true, .notRecordingYet, .saved(length: 42, isLast: true), .writing),
            (
                .recording(.ask), false, .recordingStopped, .saved(length: 42, isLast: false),
                .full(.getText(opensApp: false))
            ),
            (
                .recording(.openApp), true, .notRecordingYet, .saved(length: 42, isLast: true),
                .full(.getText(opensApp: true))
            ),
            (.recording(.onlyByHand), false, .recordingStopped, .saved(length: 42, isLast: false), .byHand),
            (.recording(.needsModel), true, .notRecordingYet, .saved(length: 42, isLast: true), .byHand),
            (.lost, false, .notSaved, .sayItAgain, .lost),
            (.text(mayBeInserted: false), false, .textIsReady, .fromLastDictation, .full(.insert)),
            (.text(mayBeInserted: false), true, .notRecordingYet, .lastTextWaits, .full(.insert)),
            (.text(mayBeInserted: true), true, .notRecordingYet, .mayBeInserted, .full(.insert)),
        ] as [(Stage, Bool, Sheet.Title, Sheet.Fact, Sheet.Dock)])
    func eachCaseHasItsPage(
        stage: Stage, isAfterMicrophone: Bool, title: Sheet.Title, fact: Sheet.Fact, dock: Sheet.Dock
    ) throws {
        let page = try #require(opened(stage, isAfterMicrophone: isAfterMicrophone).page)
        #expect(page.title == title)
        #expect(page.fact == fact)
        #expect(page.dock == dock)
        let errand: Sheet.Page.Errand? =
            switch stage {
            case .recording(.onlyByHand): .text
            case .recording(.needsModel): .model
            default: nil
            }
        #expect(page.errand == errand)
    }

    // Bug: "Your recording is saved" for one that is not, or only in part.
    @Test func itNeverPromisesTooMuch() throws {
        let part = StoppedDictation.Beginning(saved: 30, missing: 12)
        for stage in [Stage.writing, .recording(.openApp)] {
            var dictation = StoppedDictation(requestId: UUID(), stage: stage, saved: .unknown, length: 42)
            let sheet = OpenSheet()
            sheet.open(dictation, isAfterMicrophone: false, now: start)
            #expect(sheet.page?.fact == .recording(length: 42))
            #expect(sheet.page?.words == .heard(isIntroduced: false))
            dictation.saved = .beginning(part)
            sheet.open(dictation, isAfterMicrophone: true, now: start)
            #expect(sheet.page?.fact == .beginning(part), "the loss is said again after the microphone")
            #expect(sheet.page?.words == .heard(isIntroduced: true))
            _ = sheet.tap(.left, now: start + 1)
            #expect(sheet.page?.fact == .firstPart(30))
        }
    }

    // Bug: the sheet covers the keys for an old text, or after "Later", or not at all when a dictation has just stopped.
    @Test(arguments: stages, [true, false])
    func itOpensByItselfOnlyForNews(stage: Stage, isPutAside: Bool) {
        let sheet = OpenSheet()
        let isText: Bool = if case .text = stage { true } else { false }
        let dictation = StoppedDictation(requestId: UUID(), stage: stage, isPutAside: isPutAside)
        _ = sheet.follow(.stopped, dictation, now: start)
        #expect((sheet.page != nil) == (!isText && !isPutAside))
        #expect(dictation.barLine != nil || stage == .lost, "what waits has to stand somewhere")
    }

    // Bug: the buttons change while a finger is on its way, and the check mark throws the recording away.
    @Test(arguments: stages, Sheet.Place.allCases)
    func aTouchRightAfterAChangeDoesNothing(stage: Stage, place: Sheet.Place) {
        let sheet = opened(stage)
        let page = sheet.page
        #expect(sheet.tap(place, now: start + 0.4) == nil)
        #expect(sheet.page == page)

        // Every other change counts too: the question, the answer, other buttons, and the way back to the listening sheet.
        _ = sheet.tap(.left, now: start + 1)
        #expect(!sheet.accepts(now: start + 1.4) || stage == .lost)
        _ = sheet.tap(.left, now: start + 2)
        #expect(!sheet.accepts(now: start + 2.4) || stage == .lost)
        _ = sheet.follow(
            .stopped, StoppedDictation(requestId: UUID(), stage: .recording(.ask)), now: start + 3)
        #expect(!sheet.accepts(now: start + 3.4))
        #expect(sheet.accepts(now: start + 3.6))
        _ = sheet.follow(recording, nil, now: start + 4)
        #expect(sheet.page == nil)
        #expect(!sheet.accepts(now: start + 4.4), "X would throw the recording away")
        #expect(sheet.accepts(now: start - 3_600), "a clock that was set back blocks nothing")
    }

    // Bug: a look at the files that changes nothing blocks the buttons for ever.
    @Test func lookingAgainDoesNotBlockTheButtons() {
        let sheet = OpenSheet()
        let dictation = StoppedDictation(requestId: UUID(), stage: .recording(.openApp))
        for step in 0..<10 { _ = sheet.follow(.stopped, dictation, now: start + Double(step) * 0.2) }
        #expect(sheet.accepts(now: start + 1.8))
    }

    // MARK: What a tap does

    // Bug: one tap, or two in the same place, lose what the user has said. Or the main button starts a new dictation over a
    // saved one.
    @Test(arguments: stages, Sheet.Place.allCases)
    func noTapInOnePlaceLosesAnything(stage: Stage, place: Sheet.Place) {
        let sheet = opened(stage)
        var actions: [Sheet.Action] = []
        for second in 1...4 {
            if let action = sheet.tap(place, now: start + Double(second)) { actions.append(action) }
        }
        #expect(!actions.contains(.throwAway))
        #expect(actions.contains(.startAgain) == (stage == .lost && place == .main))
        #expect(actions.contains(.close) == (stage == .lost && [.left, .escape].contains(place)))
        #expect(place != .elsewhere || actions.isEmpty)
    }

    @Test func eachButtonDoesWhatItSays() {
        for stage in Self.stages where stage != .lost {
            var sheet = opened(stage)
            #expect(sheet.tap(.escape, now: start + 1) == .putAside)
            #expect(sheet.page == nil)

            sheet = opened(stage)
            #expect(sheet.tap(.left, now: start + 1) == nil)
            #expect(sheet.page?.title == .throwItAway && sheet.page?.dock == .question)
            #expect(sheet.tap(.second, now: start + 2) == nil)
            #expect(sheet.tap(.left, now: start + 3) == .keep)
            #expect(sheet.page?.isAsking == false)
            _ = sheet.tap(.left, now: start + 4)
            #expect(sheet.tap(.escape, now: start + 5) == .keep)
            _ = sheet.tap(.left, now: start + 6)
            #expect(sheet.tap(.main, now: start + 7) == .throwAway)
            #expect(sheet.page == nil)

            sheet = opened(stage)
            let main = sheet.tap(.main, now: start + 1)
            switch stage {
            case .writing: #expect(main == nil)
            case .recording(.ask), .recording(.openApp): #expect(main == .getText)
            case .recording(.onlyByHand), .recording(.needsModel): #expect(main == .putAside)
            case .text: #expect(main == .insert)
            case .lost: break
            }
            #expect(
                opened(stage).page?.dock == .byHand || opened(stage).tap(.second, now: start + 1) == .putAside
            )
        }
        #expect(opened(.lost).tap(.left, now: start + 1) == .close)
        #expect(opened(.lost).tap(.main, now: start + 1) == .startAgain)
    }

    // Bug: a double tap on "Start again" starts a recording and also ends it, because the check mark comes to the same place.
    @Test func startAgainIsNotTheCheckMarkToo() {
        let sheet = opened(.lost)
        #expect(sheet.tap(.main, now: start + 1) == .startAgain)
        #expect(!sheet.accepts(now: start + 1.3))
        #expect(sheet.accepts(now: start + 1.6))
    }

    // Bug: the first touch after "Text inserted" already does something else.
    @Test(arguments: Sheet.Place.allCases)
    func theFirstTouchOnlyClosesTheNews(place: Sheet.Place) {
        let sheet = opened(.writing)
        #expect(!sheet.inserted(isNews: true, length: 42, now: start + 5))
        #expect(sheet.page?.title == .textInserted)
        #expect(sheet.page?.fact == .stopped(at: 42))
        #expect(sheet.page?.words == .insertedText)
        // The app is a moment behind, or has said that it is done.
        #expect(!sheet.follow(.ready, nil, now: start + 5.2))
        #expect(sheet.page?.title == .textInserted)
        #expect(sheet.tap(place, now: start + 5.4) == nil)
        #expect(sheet.tap(place, now: start + 6) == .close)
        #expect(sheet.page == nil)
    }

    @Test func aTextThatTheUserAskedForClosesTheSheet() {
        let sheet = opened(.writing)
        #expect(!sheet.inserted(isNews: false, length: 42, now: start + 5))
        #expect(sheet.page == nil)
    }

    // MARK: The alarm

    // Bug: the phone buzzes three times for something the user knows, or again and again, or not at all.
    @Test func theAlarmComesOnceAndOnlyToSomebodyWhoSpeaks() {
        let dictation = StoppedDictation(requestId: UUID(), stage: .recording(.openApp))
        let sheet = OpenSheet()
        #expect(!sheet.follow(recording, nil, now: start))
        #expect(sheet.follow(.stopped, dictation, now: start + 2))
        #expect(!sheet.follow(.stopped, dictation, now: start + 2.2))
        #expect(!sheet.follow(.soundWaiting, dictation, now: start + 4))
        // Sound comes back, and ends again.
        #expect(!sheet.follow(recording, nil, now: start + 5))
        #expect(sheet.follow(.stopped, dictation, now: start + 7))

        // The keyboard opens over a dictation that has stopped long ago.
        sheet.appear()
        #expect(sheet.page == nil)
        #expect(!sheet.follow(.stopped, dictation, now: start + 60))
        #expect(sheet.page != nil)

        // After the check mark nobody speaks any more.
        var asked = dictation
        asked.isUnasked = false
        sheet.appear()
        #expect(!sheet.follow(recording, nil, now: start + 70))
        #expect(!sheet.follow(.soundWaiting, asked, now: start + 80))
        #expect(sheet.page != nil)
    }

    // Bug: a short recording is cut off, its text is there at once, and somebody goes on speaking to nobody.
    @Test func aTextThatIsFasterThanTheSheetRaisesTheAlarmToo() {
        let sheet = OpenSheet()
        #expect(!sheet.follow(recording, nil, now: start))
        #expect(sheet.inserted(isNews: true, length: 3, now: start + 1))

        // The alarm came before the text did.
        sheet.appear()
        let dictation = StoppedDictation(requestId: UUID(), stage: .writing)
        #expect(!sheet.follow(recording, nil, now: start + 10))
        #expect(sheet.follow(.transcribing, dictation, now: start + 12))
        #expect(!sheet.inserted(isNews: true, length: 3, now: start + 13))

        // The user has asked for the text.
        sheet.appear()
        #expect(!sheet.follow(recording, nil, now: start + 20))
        #expect(!sheet.inserted(isNews: false, length: 3, now: start + 22))
    }

    // MARK: Together with the files

    /// The part of the keyboard that connects the sheet with the files.
    private final class Screen {
        let world = TwoProcesses()
        var sheet = StoppedSheet()
        var alarms = 0
        /// iOS reports the new text before it is all in, and the keyboard looks at the files again.
        var looksWhileTyping = false

        init() {
            world.whileTyping = { [unowned self] in
                let isAlarming = sheet.inserted(
                    isNews: world.client.stoppedByItself,
                    length: world.client.recordedLength(now: world.now), now: world.now)
                if isAlarming { alarms += 1 }
                if looksWhileTyping { look() }
            }
        }

        func look() {
            let field = world.field
            if !sheet.letsTextIn { world.field = nil }
            world.refresh()
            world.field = field
            if sheet.follow(world.client.state, world.client.stopped, now: world.now) { alarms += 1 }
        }

        func pass(_ seconds: TimeInterval) {
            for _ in 0..<Int((seconds * 5).rounded()) {
                world.wait(0.2)
                world.runHost()
                look()
            }
        }

        func tap(_ place: StoppedSheet.Place) -> StoppedSheet.Action? {
            let action = sheet.tap(place, of: world.client, now: world.now)
            if action == .insert { world.tapChip() }
            look()
            return action
        }

        func record() -> UUID {
            world.savesSound = true
            world.launchHost()
            world.setSession(expiresAt: world.now + 600)
            world.showKeyboard()
            world.startRecording()
            for _ in 0..<25 {
                world.hear()
                pass(0.2)
            }
            world.hear()
            return world.requestId!
        }
    }

    // Bug: a call ends the recording, and the user learns nothing, learns it twice, or the next touch types a letter.
    // Or iOS reports the text while it is typed, and the keyboard takes its own look at the files for the end of the news.
    @Test(arguments: [true, false])
    func aCallSaysThatTheTextIsIn(looksWhileTyping: Bool) throws {
        let screen = Screen()
        screen.looksWhileTyping = looksWhileTyping
        let id = screen.record()
        screen.world.host?.startedTranscribing(id, wasCutOff: true, now: screen.world.now)
        screen.pass(1)
        #expect(screen.alarms == 1)
        #expect(screen.sheet.page?.title == .recordingStopped && screen.sheet.page?.dock == .writing)
        screen.world.host?.complete(id, text: "Hello", now: screen.world.now)
        screen.pass(1)
        #expect(screen.world.document == ["Hello"])
        #expect(screen.sheet.page?.title == .textInserted)
        guard case .stopped(let length?) = screen.sheet.page?.fact else {
            return #expect(Bool(false), "it says when")
        }
        #expect(abs(length - 5) < 0.5)
        #expect(screen.alarms == 1)
        #expect(screen.world.client.saidThatItStopped, "or \"Recording stopped early\" comes after the sheet")
        #expect(screen.tap(.main) == .close)
        #expect(screen.sheet.page == nil)
    }

    // Bug: a muted headset, and then Stop in the Live Activity. The sheet closes and does not say that the text is in.
    @Test func aSilentDictationThatTheAppEndsSaysThatTheTextIsIn() {
        let screen = Screen()
        let (world, id) = (screen.world, screen.record())
        screen.pass(3)
        #expect(screen.sheet.page?.title == .recordingStopped)
        world.host?.startedTranscribing(id, now: world.now)
        screen.pass(1)
        world.host?.complete(id, text: "Hello", now: world.now)
        screen.pass(1)
        #expect(world.document == ["Hello"])
        #expect(screen.sheet.page?.title == .textInserted)
        #expect(screen.alarms == 1)
    }

    // Bug: the text comes while the user is asked whether to throw it away. It goes into the field all the same, the
    // question becomes another one under the finger, or the text is lost.
    @Test(arguments: [true, false])
    func aTextThatComesDuringTheQuestionWaits(isKept: Bool) throws {
        let screen = Screen()
        let (world, id) = (screen.world, screen.record())
        world.host?.startedTranscribing(id, wasCutOff: true, now: world.now)
        screen.pass(1)
        #expect(screen.tap(.left) == nil)
        let question = screen.sheet.page
        #expect(question?.dock == .question)
        world.host?.complete(id, text: "Hello", now: world.now)
        screen.pass(1)
        #expect(world.document.isEmpty)
        #expect(screen.sheet.page == question)
        #expect(screen.tap(isKept ? .left : .main) == (isKept ? .keep : .throwAway))
        screen.pass(1)
        #expect(world.document == (isKept ? ["Hello"] : []))
        #expect((screen.sheet.page?.title == .textInserted) == isKept)
        #expect(try world.keyboardStore.readResult(id) == nil, "the app deletes it in both cases")
        #expect(world.sounds.files.isEmpty)
    }

    // Bug: sound comes back while the user is asked, and "Throw away" ends a dictation that goes on.
    @Test func soundThatComesBackTakesTheQuestionAway() {
        let screen = Screen()
        let id = screen.record()
        screen.pass(3)
        _ = screen.tap(.left)
        screen.pass(1)
        #expect(screen.sheet.page?.dock == .question)
        screen.world.hear()
        screen.look()
        #expect(screen.sheet.page == nil)
        #expect(screen.tap(.main) == nil)
        #expect(screen.world.requestId == id)
        #expect((try? screen.world.keyboardStore.readIntent())??.desired == .record)
    }

    // Bug: "Later" does not give the keys back, the sheet comes again by itself, or the way back to it is gone.
    @Test func laterTypeAndComeBack() throws {
        let screen = Screen()
        let (world, id) = (screen.world, screen.record())
        world.killHost()
        screen.pass(5)
        #expect(screen.sheet.page?.dock == .full(.getText(opensApp: true)))
        #expect(screen.tap(.second) == .putAside)
        // The user types.
        world.client.dismissFailure(now: world.now)
        screen.pass(10)
        #expect(screen.sheet.page == nil)
        #expect(world.client.stopped?.barLine == .recordingSaved)
        #expect(world.tapMic() == .showWaiting)
        screen.sheet.open(try #require(world.client.stopped), isAfterMicrophone: true, now: world.now)
        screen.pass(1)
        #expect(screen.sheet.page?.title == .notRecordingYet)
        #expect(screen.tap(.main) == .getText)
        #expect(world.requestId == id)
        guard case .open = world.client.getText(now: world.now) else {
            return #expect(Bool(false), "the app has to write it")
        }
        screen.look()
        #expect(screen.sheet.page?.dock == .writing)
        world.openApp()
        world.host?.complete(id, text: "Hello", now: world.now)
        screen.look()
        #expect(world.document == ["Hello"])
        #expect(screen.sheet.page == nil, "the user asked for it, and sees it in the field")
        #expect(screen.alarms == 1)
    }

    // Bug: the text of another field comes, and the open sheet hides it or types it.
    @Test func aTextForAnotherFieldIsOffered() throws {
        let screen = Screen()
        let (world, id) = (screen.world, screen.record())
        world.host?.startedTranscribing(id, wasCutOff: true, now: world.now)
        screen.pass(1)
        world.field = UUID()
        world.host?.complete(id, text: "Hello", now: world.now)
        screen.pass(1)
        #expect(world.document.isEmpty)
        #expect(screen.sheet.page?.title == .textIsReady)
        #expect(screen.tap(.main) == .insert)
        #expect(world.document == ["Hello"])
        #expect(screen.sheet.page == nil)
    }

    // Bug: "Start again" and "Close" leave the message above the keys, or the sheet comes back.
    @Test func whatIsLostIsClosedForGood() {
        let screen = Screen()
        let world = screen.world
        world.launchHost()
        world.showKeyboard()
        world.startRecording()
        world.hear()
        screen.look()
        world.killHost()
        screen.pass(5)
        #expect(screen.sheet.page?.title == .notSaved)
        #expect(screen.tap(.left) == .close)
        screen.pass(2)
        #expect(screen.sheet.page == nil)
        #expect(!world.client.holdsDictation && world.client.stopped == nil)
    }
}

/// `#expect` cannot call what changes a value, but it can call an object.
private final class OpenSheet {
    private var sheet = StoppedSheet()

    var page: StoppedSheet.Page? { sheet.page }
    func accepts(now: Date) -> Bool { sheet.accepts(now: now) }
    func appear() { sheet.appear() }
    func open(_ stopped: StoppedDictation, isAfterMicrophone: Bool, now: Date) {
        sheet.open(stopped, isAfterMicrophone: isAfterMicrophone, now: now)
    }
    func inserted(isNews: Bool, length: TimeInterval?, now: Date) -> Bool {
        sheet.inserted(isNews: isNews, length: length, now: now)
    }
    func follow(_ state: DictationClient.State, _ stopped: StoppedDictation?, now: Date) -> Bool {
        sheet.follow(state, stopped, now: now)
    }
    func tap(_ place: StoppedSheet.Place, now: Date) -> StoppedSheet.Action? {
        sheet.tap(place, now: now)
    }
}
