import Foundation
import Testing

@testable import EzraIPC

/// The keyboard knows within two seconds that a dictation has stopped, and never says so in one that goes on.
@Suite struct StoppedDictationTests {
    private let world = TwoProcesses()

    /// The user speaks for five seconds in a session, behind another app.
    private func record(saves: Bool? = true) throws -> UUID {
        world.savesSound = saves != nil
        world.launchHost()
        world.setSession(expiresAt: world.now + 600)
        world.showKeyboard()
        world.startRecording()
        let id = try #require(world.requestId)
        world.host?.publish(savesSound: saves, for: id, now: world.now)
        world.say("The waterfall")
        world.speak(5)
        #expect(isRecording)
        return id
    }

    private var isRecording: Bool {
        if case .recording = world.client.state { true } else { false }
    }

    /// The app lives, and the keyboard looks all the time.
    private func pass(_ seconds: TimeInterval) {
        for _ in 0..<Int((seconds * 10).rounded()) {
            world.wait(0.1)
            world.runHost()
            world.refresh()
        }
    }

    private func elapsed() throws -> TimeInterval { try #require(world.client.elapsed(at: world.now)) }

    // MARK: Knowing it

    // Bug: a false alarm in a good dictation, one that never goes away, or a clock that runs on over the silence.
    @Test func aGapIsNoAlarmAndSoundEndsTheAlarm() throws {
        _ = try record()
        world.killHost()
        let start = try elapsed()
        world.wait(0.6)
        world.refresh()
        #expect(!world.client.isQuiet)
        let probes = world.probeCount
        world.wait(0.2)
        world.refresh()
        #expect(world.client.isQuiet)
        #expect(world.probeCount == probes + 1)
        #expect(try abs(elapsed() - start - 0.7) < 0.02)
        world.wait(0.6)
        world.refresh()
        #expect(isRecording, "1.4 seconds can still be a gap")
        #expect(world.probeCount == probes + 1, "one is enough")
        #expect(try abs(elapsed() - start - 0.7) < 0.02, "it stands")
        world.wait(0.2)
        #expect(world.refresh() == .stopped)
        #expect(world.client.words == "The waterfall")
        #expect(world.client.stopped?.isUnasked == true)

        world.hear()
        world.refresh()
        #expect(isRecording)
        #expect(world.client.stopped == nil)
        #expect(!world.client.isQuiet)
        #expect(try abs(elapsed() - start - 1.6) < 0.02, "the true time")
        #expect(!world.client.saidThatItStopped)
    }

    // Bug: the clock runs over a dead microphone, because the app still answers. Or "Get the text" opens an app that is
    // there, or its text is gone after ten minutes although the keyboard has said that the recording stopped.
    @Test func anAppThatAnswersWithoutSoundHasStopped() throws {
        let id = try record()
        pass(1.6)
        #expect(world.client.state == .stopped)
        pass(10)
        #expect(world.client.state == .stopped)
        #expect(world.client.stopped?.stage == .recording(.ask))
        #expect(world.client.stopped?.saved == .everything)
        #expect(abs(try #require(world.client.stopped?.length) - 5) < 0.01)
        #expect(world.client.getText(now: world.now) == .fetching)
        world.runHost()
        #expect(world.commands.last == .finish(requestId: id))
        // Sound comes back before the app has ended the recording. What the keyboard has said stays true.
        world.hear()
        world.host?.startedTranscribing(id, now: world.now)
        #expect(world.refresh() == .transcribing)
        #expect(world.client.stopped?.stage == .writing)
        #expect(world.client.wasCutOff)
        #expect(world.host?.complete(id, text: "Hello", now: world.now) != world.now + 600)
        world.refresh()
        #expect(world.document == ["Hello"])
        #expect(world.opened.isEmpty)
    }

    // Bug: a muted headset, and then the app ends the recording by itself: at the limit, by Stop in the Live Activity, or
    // with the session. The keyboard has said that the recording is saved, and its text is gone after ten minutes.
    @Test(arguments: [20.0, 290.0])
    func aSilentRecordingThatTheAppEndsKeepsItsText(silence: TimeInterval) throws {
        let id = try record()
        pass(1.6)
        #expect(world.client.stopped?.saved == .everything)
        world.hideKeyboard()
        world.wait(silence - 1.6)
        // The zeros are in the file too, so it is young.
        world.sounds.append(id, seconds: silence, at: world.now)
        world.host?.startedTranscribing(id, now: world.now)
        world.host?.complete(id, text: "Hello", now: world.now)
        world.wait(11 * 60)
        world.host?.cleanUp(now: world.now)
        world.showKeyboard()
        #expect(world.client.state == .resultWaiting(mayBeInserted: false))
        #expect(world.client.stopped?.stage == .text(mayBeInserted: false))
        #expect(world.tapChip())
        #expect(world.document == ["Hello"])
    }

    // Bug: a busy app is taken for a dead one while its recording goes on.
    @Test func anAppThatOnlyWritesItsLoudnessIsAlive() throws {
        _ = try record(saves: nil)
        world.losesSignals = true
        for _ in 0..<100 {
            world.speak(0.2)
            #expect(isRecording && world.client.words == "The waterfall")
        }
    }

    // Bug: "Listening…" over a dictation that died an hour ago, or its words three days later.
    @Test(arguments: [true, false], [(3_600.0, true), (3 * 24 * 3_600.0, false)])
    func aKeyboardThatOpensLaterKnowsItAtOnce(isNew: Bool, when: (time: TimeInterval, isOffered: Bool)) throws
    {
        _ = try record()
        world.hideKeyboard()
        world.killHost()
        world.wait(when.time)
        if isNew { world.restartKeyboard() } else { world.showKeyboard() }
        #expect(!isRecording)
        #expect((world.client.state == .stopped) == when.isOffered)
        #expect((world.client.words == "The waterfall") == when.isOffered)
        #expect(world.client.holdsDictation == when.isOffered)
        world.wait(4)
        world.refresh()
        #expect((world.client.state == .soundWaiting) == when.isOffered, "it goes on without a new word")
        #expect((world.client.words == "The waterfall") == when.isOffered)
        guard when.isOffered else { return }
        #expect(world.client.stopped?.stage == .recording(.openApp))
        #expect(world.client.stopped?.length.map { abs($0 - 5) < 0.01 } == true, "not an hour")
        guard case .open = world.client.getText(now: world.now) else {
            return #expect(Bool(false), "nobody else can write it")
        }
    }

    // Bug: the clock of the iPhone is set back, and a good dictation raises the alarm, or a dead one never does.
    // Ten seconds are less than the keyboard has already watched.
    @Test(arguments: [true, false], [10.0, 3_600.0])
    func aClockThatIsSetBackProvesNothing(isAlive: Bool, by seconds: TimeInterval) throws {
        _ = try record()
        world.speak(25)
        world.wait(-seconds)
        world.refresh()
        #expect(isRecording, "not even for one look")
        if !isAlive { world.killHost() }
        // The loudness has a time from the future.
        for second in 1...5 {
            pass(1)
            #expect(world.client.state != .stopped)
            #expect(isRecording == (isAlive || second <= 3), "after \(second) seconds")
        }
        #expect(isAlive || world.client.state == .soundWaiting)
        guard isAlive else { return }
        world.speak(2)
        #expect(isRecording)
        pass(1.6)
        #expect(world.client.state == .stopped, "the clocks agree again")
    }

    // Bug: the file cannot be written, and every dictation ends in an alarm.
    @Test func withoutAnyLoudnessTheProbeDecides() throws {
        _ = try record()
        try FileManager.default.removeItem(at: world.directory.appending(path: "ipc/meter.bin"))
        pass(10)
        #expect(isRecording)
        world.killHost()
        pass(3.6)
        #expect(world.client.state == .soundWaiting)
    }

    // Bug: the app writes a moment after the keyboard has read the time. That time counts as one from the future, and the
    // dictation as dead.
    @Test func aStatusThatIsAMomentYoungerIsNotFromTheFuture() throws {
        _ = try record()
        try FileManager.default.removeItem(at: world.directory.appending(path: "ipc/meter.bin"))
        pass(10)
        world.wait(0.3)
        world.host?.answerProbe(now: world.now)
        world.wait(-0.3)
        world.refresh()
        #expect(isRecording)
    }

    // Bug: a normal check mark raises the alarm, because its sound has ended.
    @Test(arguments: [true, false])
    func aCheckMarkIsNoAlarm(appIsBusy: Bool) throws {
        let id = try record()
        world.tapMic()
        if !appIsBusy {
            world.runHost()
            world.host?.startedTranscribing(id, now: world.now)
        }
        for _ in 0..<15 {
            world.wait(0.2)
            #expect(world.refresh() == .transcribing)
            #expect(world.client.stopped == nil)
        }
        world.host?.startedTranscribing(id, now: world.now)
        world.host?.complete(id, text: "Hello", now: world.now)
        #expect(try world.keyboardStore.readResult(id)?.keepUntil == nil)
        world.refresh()
        #expect(world.document == ["Hello"])
        #expect(!world.client.wasCutOff)
    }

    // Bug: the app dies after the check mark, and the phone buzzes three times for somebody who has stopped speaking.
    @Test func anAppThatDiesAfterTheCheckMarkIsNoAlarm() throws {
        let id = try record()
        world.tapMic()
        world.runHost()
        world.host?.startedTranscribing(id, now: world.now)
        world.killHost()
        pass(3.6)
        #expect(world.client.state == .soundWaiting)
        #expect(world.client.stopped?.isUnasked == false)
    }

    // Bug: the five minutes are over, the app ends the recording as it should, and the keyboard cries wolf.
    @Test func theLimitIsNoAlarm() throws {
        let id = try record()
        world.speak(DictationLimit.duration - 5.6)
        for _ in 0..<15 {
            world.wait(0.2)
            world.refresh()
            #expect(isRecording)
        }
        world.host?.startedTranscribing(id, now: world.now)
        #expect(world.refresh() == .transcribing)
        #expect(world.client.stopped == nil)
        #expect(!world.client.wasCutOff)
    }

    // Bug: the loudness of the last dictation counts for the new one, and raises the alarm before a word was said.
    @Test func theLoudnessOfTheLastDictationDoesNotCount() throws {
        _ = try record()
        world.client.cancel(now: world.now)
        world.runHost()
        world.wait(60)
        world.runHost()
        world.refresh()
        world.startRecording()
        #expect(isRecording)
        pass(1.4)
        #expect(isRecording)
        pass(0.2)
        #expect(world.client.state == .stopped, "but silence from the start is one")
    }

    // MARK: What is saved

    // Bug: "Your recording is saved" for one that is only in the app's memory, or that lacks its end.
    @Test func onlyWhatTheAppSaysIsSaved() throws {
        let id = try record(saves: nil)
        pass(1.6)
        #expect(world.client.stopped?.saved == .unknown)
        world.speak(3)
        world.host?.publish(savesSound: true, for: id, now: world.now)
        pass(1.6)
        #expect(world.client.stopped?.saved == .everything)
        world.speak(3)
        world.host?.publish(savesSound: false, for: id, now: world.now)
        let savedUntil = world.now
        world.speak(12)
        pass(1.6)
        #expect(world.client.stopped?.saved == .unknown, "a living app still has the rest")
        world.killHost()
        pass(3.6)
        #expect(world.client.state == .soundWaiting)
        guard case .beginning(let part?) = world.client.stopped?.saved else {
            return #expect(Bool(false), "the keyboard has to say how much is missing")
        }
        #expect(abs(part.missing - 12) < 0.01)
        #expect(abs(part.saved + part.missing - (world.client.stopped?.length ?? 0)) < 0.01)
        #expect(try world.keyboardStore.readStatus()?.savedUntil == savedUntil)

        // An app from before this field.
        var status = try #require(try world.keyboardStore.readStatus())
        status.savedUntil = nil
        try world.hostStore.writeStatus(status)
        world.refresh()
        #expect(world.client.stopped?.saved == .beginning(nil))
    }

    // Bug: nothing is saved, and the keyboard offers a text. Or it says so and hides the last words.
    @Test func nothingIsSaved() throws {
        _ = try record(saves: nil)
        world.killHost()
        pass(1.6)
        #expect(world.client.state == .stopped)
        pass(3)
        #expect(world.client.state == .hostSilent)
        #expect(world.client.stopped?.stage == .lost)
        #expect(world.client.words == "The waterfall")
        #expect(!world.client.holdsDictation, "the microphone starts again")
        world.client.dismissFailure(now: world.now)
        #expect(world.client.stopped == nil && world.client.words == nil)
    }

    // MARK: Later

    // Bug: after "Later" the text lands between the words that the user types now, or the next keyboard has forgotten it.
    // Or the microphone stays on for a sentence that nobody says.
    @Test(arguments: [true, false])
    func laterLetsTheTextWait(isNew: Bool) throws {
        let id = try record()
        pass(1.6)
        world.client.putAside(now: world.now)
        world.runHost()
        #expect(world.commands.last == .finish(requestId: id))
        world.host?.startedTranscribing(id, now: world.now)
        if isNew { world.restartKeyboard() }
        world.refresh()
        #expect(world.client.stopped?.stage == .writing && world.client.stopped?.isPutAside == true)
        world.host?.complete(id, text: "Hello", now: world.now)
        #expect(world.refresh() == .resultWaiting(mayBeInserted: false))
        #expect(world.document.isEmpty)
        #expect(world.tapMic() == .showWaiting)
        #expect(world.tapChip())
        #expect(world.document == ["Hello"])
    }

    // Bug: "Later" for good. The user asks for the text, and it still does not come in.
    @Test func askingForTheTextEndsLater() throws {
        let id = try record()
        world.killHost()
        pass(4)
        world.client.putAside(now: world.now)
        #expect(world.client.stopped?.isPutAside == true)
        _ = world.client.getText(now: world.now)
        #expect(world.client.stopped?.isPutAside == false)
        #expect(world.openApp() == .recover(requestId: id))
        world.host?.complete(id, text: "Hello", now: world.now)
        world.showKeyboard()
        #expect(world.document == ["Hello"])
    }

    // Bug: a finger that held the microphone lifts after the alarm. It throws the recording away, opens the app, or makes
    // the keyboard say that somebody writes the text.
    @Test(arguments: [true, false])
    func aFingerThatLiftsLateLosesNothing(isAlive: Bool) throws {
        let id = try record()
        if !isAlive { world.killHost() }
        pass(1.6)
        #expect(world.client.state == .stopped)
        #expect(!world.client.cancel(now: world.now), "X was meant for the listening sheet")
        #expect(world.client.finish(now: world.now))
        world.refresh()
        #expect(world.opened.isEmpty)
        #expect(world.client.stopped?.stage == (isAlive ? .writing : .recording(.openApp)))
        #expect(world.openApp() == (isAlive ? .finish(requestId: id) : .recover(requestId: id)))
    }

    // Bug: iOS has refused to open the app, and the button goes on to promise it. Or it never promises it again.
    @Test func aRefusalLeavesItToTheUser() throws {
        _ = try record()
        world.killHost()
        pass(1.6)
        #expect(world.client.stopped?.stage == .recording(.openApp))
        guard case .open = world.client.getText(now: world.now) else {
            return #expect(Bool(false), "it has to try")
        }
        world.client.handoffFailed(now: world.now)
        #expect(world.client.stopped?.stage == .recording(.onlyByHand))
        world.refresh()
        #expect(world.client.stopped?.stage == .recording(.onlyByHand))
        world.showKeyboard()
        #expect(world.client.stopped?.stage == .recording(.openApp))
    }

    // Bug: another process of the keyboard notes that the dictation has stopped, and forgets the field on the way. The text
    // no longer finds it.
    @Test func anotherKeyboardKeepsTheField() throws {
        _ = try record()
        let field = world.field
        world.client.cancel(now: world.now)
        world.runHost()
        let other = DictationClient(
            store: world.keyboardStore, privateDirectory: world.directory.appending(path: "private"),
            urlScheme: "test", post: { _ in })
        world.startRecording()
        let id = try #require(world.requestId)
        world.speak(1)
        world.wait(1.6)
        other.appear(now: world.now)
        other.refresh(field: UUID(), now: world.now) { _ in }
        #expect(other.state == .stopped)
        world.host?.startedTranscribing(id, wasCutOff: true, now: world.now)
        world.host?.complete(id, text: "Hello", now: world.now)
        world.field = field
        world.restartKeyboard()
        #expect(world.document == ["Hello"])
    }
}
