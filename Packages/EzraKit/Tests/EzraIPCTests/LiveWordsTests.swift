import Foundation
import Testing

@testable import EzraIPC

/// The words that the keyboard shows while the user speaks. Two promises matter most: they are never inserted, and
/// those of an old or cancelled dictation never come back on screen.
@Suite struct LiveWordsTests {
    private let world = TwoProcesses()

    /// The user speaks, and the first words are on screen.
    private func record(_ words: String = "waterfall") {
        world.launchHost()
        world.showKeyboard()
        world.startRecording()
        world.say(words)
        world.refresh()
        #expect(world.client.words == words)
    }

    /// The names of all files of both processes that contain `text`, also hidden ones.
    private func files(containing text: String) throws -> [String] {
        let files = try #require(
            FileManager.default.enumerator(at: world.directory, includingPropertiesForKeys: nil))
        return files.compactMap { $0 as? URL }
            .filter { (try? Data(contentsOf: $0))?.range(of: Data(text.utf8)) != nil }
            .map(\.lastPathComponent)
    }

    // MARK: The way to the keyboard

    @Test func theyFollowTheVoiceAndStayUntilTheTextArrives() {
        world.launchHost()
        world.showKeyboard()
        #expect(world.client.words == nil)
        world.tapMic()
        world.runHost()
        world.refresh()
        #expect(world.client.words == "", "the sheet has to know its layout before the first word")
        world.host?.startedRecording(world.requestId!, savesSound: nil, now: world.now)
        for words in ["one", "one two", "won too three"] {
            world.say(words)
            world.refresh()
            #expect(world.client.words == words)
        }

        world.tapMic()
        world.runHost()
        world.host?.startedTranscribing(world.requestId!, now: world.now)
        #expect(world.refresh() == .transcribing)
        #expect(world.client.words == "won too three", "the sheet must not go empty before the text is there")

        world.finishRecording(text: "One, two, three.")
        world.refresh()
        #expect(world.client.words == nil)
        #expect(world.document == ["One, two, three."])
    }

    /// The setting is off, or the iPhone is too slow or too hot. The app may make drafts all the same, for its test page.
    @Test func withoutAnOfferNoneAreSent() throws {
        world.offersWords = false
        world.launchHost()
        world.showKeyboard()
        world.startRecording()
        world.say("waterfall")
        world.refresh()
        #expect(world.client.words == nil)
        #expect(try files(containing: "waterfall").isEmpty)
    }

    /// The model turns out to be too slow before the first audio of this dictation.
    @Test func theyCanEndBeforeTheFirstAudio() {
        world.launchHost()
        world.showKeyboard()
        world.tapMic()
        world.runHost()
        world.say(nil)
        world.refresh()
        #expect(world.client.words == nil)
        world.host?.startedRecording(world.requestId!, savesSound: nil, now: world.now)
        world.refresh()
        #expect(world.client.words == nil, "the sheet would keep an empty space for them")
    }

    @Test func aLostSignalOnlyDelaysThem() {
        record()
        world.losesSignals = true
        world.say("waterfall and river")
        world.wait(0.2)
        world.refresh()
        #expect(world.client.words == "waterfall and river")
    }

    @Test func theSameWordsAreNotWrittenTwice() throws {
        record()
        let first = try #require(try world.keyboardStore.readStatus())
        world.wait(1)
        world.say("waterfall")
        #expect(try world.keyboardStore.readStatus() == first)
    }

    @Test(arguments: [
        ("a cut in a word", String(repeating: "word ", count: 500) + "end", 1_998),
        ("a cut before a word", String(repeating: "word ", count: 500), 2_000),
        ("a model that repeats itself without a space", String(repeating: "a", count: 3_000), 2_000),
        ("nothing to cut", String(repeating: "a", count: 2_000), 2_000),
    ])
    func onlyTheEndOfALongTextIsSent(name: String, words: String, length: Int) throws {
        world.launchHost()
        world.showKeyboard()
        world.startRecording()
        world.say(words)
        world.refresh()
        let shown = try #require(world.client.words)
        #expect(words.hasSuffix(shown))
        #expect(shown.count == length)
        #expect(shown.hasPrefix("word ") || !words.contains(" "), "it starts in the middle of a word")
    }

    // MARK: How they leave the disk

    enum End: CaseIterable {
        case tick, inserted, cancelled, closedInTheApp, failed, noMoreWords, replaced, terminated, relaunched
    }

    @Test(arguments: End.allCases)
    func noFileKeepsThemAfter(_ end: End) throws {
        record()
        let id = try #require(world.requestId)
        #expect(try files(containing: "waterfall") == ["status.json"])
        switch end {
        case .tick:
            world.tapMic()
            world.runHost()
            world.host?.startedTranscribing(id, now: world.now)
        case .inserted:
            world.finishRecording()
            world.refresh()
        case .cancelled:
            world.client.cancel(now: world.now)
            world.runHost()
        case .closedInTheApp: _ = world.host?.throwAway(id, now: world.now)
        case .failed: world.host?.fail(id, error: .interrupted, now: world.now)
        case .noMoreWords: world.say(nil)
        case .replaced:
            world.client.cancel(now: world.now)
            world.tapMic()
            world.runHost()
        case .terminated: world.host?.terminate(now: world.now)
        case .relaunched:
            world.killHost()
            world.launchHost()
        }
        #expect(try files(containing: "waterfall").isEmpty)
    }

    /// The disk refuses the write that ends the recording.
    @Test func theNextWriteRemovesThemIfTheLastOneFailed() throws {
        record()
        let folder = world.directory.appending(path: "ipc").path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        world.host?.startedTranscribing(world.requestId!, now: world.now)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
        #expect(try files(containing: "waterfall") == ["status.json"], "or this test shows nothing")
        world.wait(1)
        world.refresh()
        world.runHost()
        #expect(try files(containing: "waterfall").isEmpty)
    }

    // MARK: Old words never come back on screen

    @Test func theWordsOfADeadHostNeverLookAlive() throws {
        record()
        world.killHost()
        world.wait(3)
        world.refresh()
        #expect(world.client.words == "waterfall", "three seconds of silence can still be a lost signal")
        world.wait(1)
        world.refresh()
        #expect(world.client.words == "waterfall", "now the sheet says that these were the last ones")
        guard case .lost = world.client.stopped?.stage else {
            return #expect(Bool(false), "only that sheet may show them")
        }
        world.client.dismissFailure(now: world.now)
        #expect(world.client.words == nil)
        #expect(try files(containing: "waterfall") == ["status.json"], "until the app starts again")
    }

    /// For 3.5 seconds the keyboard then believes that the recording still runs, each time it opens. After a
    /// negative time, a clock that was set back, it believes so for longer.
    @Test(arguments: [-3_600, 5, 3_600, 259_200] as [TimeInterval], [false, true])
    func aDeadDictationNeverShowsItsWordsAgain(after time: TimeInterval, inANewProcess isNew: Bool) {
        record()
        world.hideKeyboard()
        world.killHost()
        world.wait(time)
        if isNew { world.restartKeyboard() } else { world.showKeyboard() }
        guard case .recording = world.client.state else {
            return #expect(Bool(false), "the danger is gone, and so is the reason for this test")
        }
        #expect(world.client.words == nil)
        // The user taps the tick in this moment.
        world.client.finish(now: world.now)
        world.refresh()
        #expect(world.client.words == nil)
    }

    @Test func aNewKeyboardShowsThemWhileTheHostLives() {
        record()
        // Nobody spoke, and no keyboard asked.
        world.wait(60)
        world.restartKeyboard()
        #expect(world.client.words == "waterfall")
    }

    @Test func aNewKeyboardHasNoneAfterTheTick() {
        record()
        world.tapMic()
        world.runHost()
        world.restartKeyboard()
        #expect(world.client.state == .transcribing)
        #expect(world.client.words == nil)
    }

    /// The words from before the tick are only in the memory of this process.
    @Test(arguments: [true, false])
    func aKeyboardThatComesBackHasForgottenThem(wasToldThatItLeft: Bool) {
        record()
        if wasToldThatItLeft {
            world.hideKeyboard()
            #expect(world.client.words == nil)
        }
        world.host?.startedTranscribing(world.requestId!, now: world.now)
        world.showKeyboard()
        #expect(world.client.state == .transcribing)
        #expect(world.client.words == nil)
    }

    @Test func aCancelledDictationLeavesNoneForTheNextOne() {
        record()
        world.client.cancel(now: world.now)
        #expect(world.client.words == nil)
        // All of the next one happens before the keyboard looks at the files again.
        world.tapMic()
        #expect(world.client.words == nil, "the host still says that the old one is being recorded")
        world.runHost()
        world.host?.startedRecording(world.requestId!, savesSound: nil, now: world.now)
        world.client.finish(now: world.now)
        world.runHost()
        world.host?.startedTranscribing(world.requestId!, now: world.now)
        #expect(world.refresh() == .transcribing)
        #expect(world.client.words == nil)
    }

    /// iOS can run two keyboard processes. This one does not hear of the new dictation before its tick.
    @Test func aDictationInAnotherKeyboardLeavesNoneHere() {
        record()
        let other = DictationClient(
            store: world.keyboardStore, privateDirectory: world.directory.appending(path: "other"),
            urlScheme: "test", post: { _ in })
        other.appear(now: world.now)
        other.refresh(field: nil, now: world.now) { _ in }
        #expect(other.cancel(now: world.now))
        world.readIntent()
        other.refresh(field: nil, now: world.now) { _ in }
        #expect(other.tapMic(field: nil, now: world.now) == .started)
        world.readIntent()
        #expect(other.finish(now: world.now))
        world.host?.startedTranscribing(world.requestId!, now: world.now)

        #expect(world.refresh() == .transcribing)
        #expect(world.client.words == nil)
    }

    enum Late: CaseIterable { case afterTheTick, afterCancelling, afterNoMoreWords, ofAnOldRequest }

    /// Nothing waits for the words, so a last draft can come at any time.
    @Test(arguments: Late.allCases)
    func lateWordsAreIgnored(_ late: Late) throws {
        record()
        let id = try #require(world.requestId)
        switch late {
        case .afterTheTick: world.host?.startedTranscribing(id, now: world.now)
        case .afterCancelling:
            world.client.cancel(now: world.now)
            world.runHost()
        case .afterNoMoreWords: world.say(nil)
        case .ofAnOldRequest:
            world.client.cancel(now: world.now)
            world.startRecording()
        }
        world.host?.publish(words: "too late", for: id, now: world.now)
        world.refresh()
        #expect(world.client.words != "too late")
        #expect(try files(containing: "too late").isEmpty)
    }

    // MARK: Never inserted

    /// The host dies, and the words are the only text that is left. The keyboard goes through every state after that.
    @Test(arguments: [false, true])
    func aDeadHostLeavesNothingToInsert(afterTheTick: Bool) {
        record()
        if afterTheTick { world.tapMic() }
        world.killHost()
        for time in [0.2, 1, 3, 5, 700] {
            world.wait(time)
            world.refresh()
            #expect(!world.tapChip())
        }
        #expect(world.client.state == .hostSilent)
        world.restartKeyboard()
        #expect(!world.tapChip())
        world.launchHost()
        #expect(world.refresh() == .failed(.hostRestarted))
        world.readIntent()
        world.tapMic()
        world.runHost()
        world.refresh()
        #expect(!world.tapChip())
        #expect(world.document.isEmpty)
    }
}
