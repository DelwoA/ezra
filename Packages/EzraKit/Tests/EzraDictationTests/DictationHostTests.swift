import EzraAudio
import EzraDictation
import EzraFormatting
import EzraIPC
import Foundation
import Synchronization
import Testing

/// The host and the client of the keyboard together, on real files, as they run in one process.
@MainActor
@Suite(.timeLimit(.minutes(5))) struct DictationHostTests {
    private struct Broken: Error {}

    /// What outlives a keyboard: its folder, the app's folder, and the field that it types into.
    @MainActor
    private final class Phone {
        let folder = FileManager.default.temporaryDirectory.appending(path: "keyboard-\(UUID().uuidString)")
        let app: HostSession
        var field = UUID()
        var typed: [String] = []
        var options = KeyboardOptions(
            dictation: DictationOptions(model: "small", removesFillers: true, showsWords: false))

        private struct NoSounds: SavedSounds {
            func all() -> [SavedSound] { [] }
            func delete(_: UUID) {}
            func setDate(_: Date, of _: UUID) {}
        }

        init(hasModel: Bool = true) {
            app = HostSession(
                store: HostStore(directory: folder.appending(path: "app")), sounds: NoSounds(), now: .now,
                post: { _ in })
            if !hasModel { options.dictation = nil }
            publish()
        }

        deinit { try? FileManager.default.removeItem(at: folder) }

        func publish() { app.publish(setup: .ready, options: options, now: .now) }

        /// Of those that wait, the ones that stay for a day.
        var keptTexts: Int {
            let store = KeyboardStore(directory: folder.appending(path: "own"))
            return results.compactMap { UUID(uuidString: String($0.dropLast(".json".count))) }
                .count { ((try? store.readResult($0)) ?? nil)?.keepUntil != nil }
        }

        var savedSeconds: Double {
            let folder = SoundFolder(folder.appending(path: "own/sounds"))
            return ((try? folder.sounds()) ?? []).reduce(0) { $0 + $1.duration / .seconds(1) }
        }

        /// As the keyboard that recorded it would.
        func addToSound(seconds: Int) throws {
            let name = try #require(sounds.first { $0.hasSuffix(".pcm") })
            let file = try FileHandle(forWritingTo: folder.appending(path: "own/sounds/\(name)"))
            try file.seekToEnd()
            try file.write(contentsOf: Data(repeating: 1, count: seconds * PCM16kMono.sampleRate * 2))
            try file.close()
        }

        var results: [String] { names(in: "own/results") }
        var sounds: [String] { names(in: "own/sounds") }
        private func names(in path: String) -> [String] {
            (try? FileManager.default.contentsOfDirectory(atPath: folder.appending(path: path).path)) ?? []
        }
    }

    /// Gives what the test says, when it says it.
    private final class Microphone: AudioSource {
        private struct State {
            var stream: AsyncThrowingStream<[Float], any Error>.Continuation?
            var starts = 0
            var failure: (any Error)?
            var isSlow = false
        }
        private let state = Mutex(State())
        private static let tenth = (0..<1_600).map { 0.2 * sin(Float($0) / 10) }

        /// Every start fails from now on.
        func fail(with error: (any Error)?) { state.withLock { $0.failure = error } }
        var starts: Int { state.withLock { $0.starts } }
        var isOn: Bool { state.withLock { $0.stream != nil } }

        func start() throws -> AsyncThrowingStream<[Float], any Error> {
            let (stream, continuation) = AsyncThrowingStream<[Float], any Error>.makeStream()
            state.withLock {
                $0.starts += 1
                $0.stream = continuation
                if let failure = $0.failure { continuation.finish(throwing: failure) }
            }
            return stream
        }

        /// The last sound comes after the stop, until `end`.
        func isSlow(_ isSlow: Bool) { state.withLock { $0.isSlow = isSlow } }
        func stop() { if !state.withLock({ $0.isSlow }) { end(nil) } }
        func end(_ error: (any Error)?) {
            state.withLock {
                $0.stream?.finish(throwing: error)
                $0.stream = nil
            }
        }

        func hear(seconds: Double) {
            state.withLock { for _ in 0..<Int(seconds * 10) { $0.stream?.yield(Self.tenth) } }
        }

        /// The loudness says which dictation it is, also after it was in a file.
        func hear(dictation: Int) {
            let loud = Float(3_000 + dictation * 10) / Float(Int16.max)
            let tenth = (0..<1_600).map { $0.isMultiple(of: 2) ? loud : -loud }
            state.withLock { for _ in 0..<10 { $0.stream?.yield(tenth) } }
        }
    }

    /// Says how many seconds it got. Waits while the test holds it.
    private final class Engine: KeyboardEngine {
        private struct State {
            var isHeld = false
            var isGone = false
            var isPreparing = false
            var loads = 0
            var calls = 0
            var mayLoadByItself = true
            var error: (any Error)?
            var writingError: (any Error)?
            var isReady = false
            var seconds: [Double] = []
            var isSilent = false
            var namesDictations = false
        }
        private let state = Mutex(State())

        /// "Text 7" for the sound of `hear(dictation: 7)`.
        func nameDictations() { state.withLock { $0.namesDictations = true } }
        func hold(_ isHeld: Bool) { state.withLock { $0.isHeld = isHeld } }
        /// Its process is gone, so nothing in it ever ends.
        func stopForGood() { state.withLock { $0.isGone = true } }
        /// Every load waits meanwhile, and no cancellation can stop it, as with Core ML.
        func prepare(_ isPreparing: Bool) { state.withLock { $0.isPreparing = isPreparing } }
        func letGo() { state.withLock { $0.isReady = false } }
        func fail(with error: (any Error)?) { state.withLock { $0.error = error } }
        /// The model loads, and then fails.
        func failToWrite(with error: (any Error)?) { state.withLock { $0.writingError = error } }
        func loadOnlyIfAsked() { state.withLock { $0.mayLoadByItself = false } }
        func hearNothing() { state.withLock { $0.isSilent = true } }
        var seconds: [Double] { state.withLock { $0.seconds } }
        var isReady: Bool { state.withLock { $0.isReady } }
        var loads: Int { state.withLock { $0.loads } }
        /// How often it was asked for a text, or for a draft.
        var calls: Int { state.withLock { $0.calls } }

        func has(_ model: String) -> Bool { model == "small" }
        func mayLoadByItself(_: String) -> Bool { state.withLock { $0.mayLoadByItself } }

        func load(_ model: String) async throws {
            #expect(has(model))
            state.withLock { $0.loads += 1 }
            while state.withLock({ $0.isGone }) { try await Task.sleep(for: .seconds(60)) }
            while state.withLock({ $0.isPreparing }) {
                await Task { try? await Task.sleep(for: .milliseconds(2)) }.value
            }
            try state.withLock {
                if let error = $0.error { throw error }
                $0.isReady = true
            }
        }

        func transcribe(_ audio: PCM16kMono, isDraft: Bool) async throws -> Transcript {
            state.withLock { $0.calls += 1 }
            while state.withLock({ $0.isGone }) { try await Task.sleep(for: .seconds(60)) }
            while state.withLock({ $0.isHeld }) { try await Task.sleep(for: .milliseconds(2)) }
            let seconds = audio.duration / .seconds(1)
            return try state.withLock {
                if let error = $0.writingError { throw error }
                $0.seconds.append(seconds)
                if $0.namesDictations {
                    let loud = (audio.samples.max() ?? 0) * Float(Int16.max)
                    return Transcript(text: "Text \(Int(((loud - 3_000) / 10).rounded()))")
                }
                return Transcript(text: $0.isSilent ? "" : isDraft ? "Draft" : "Text")
            }
        }
    }

    /// One process of the keyboard. Several can live at once, as iOS keeps one for each app.
    @MainActor
    private final class Keyboard {
        let microphone = Microphone()
        let engine = Engine()
        private(set) var host: DictationHost!
        private(set) var client: DictationClient!
        private(set) var timesHeld = 0
        private(set) var timesReturned = 0
        private(set) var learned: [String] = []
        /// Everything the user could see, in order and without repeats.
        private(set) var states: [DictationClient.State] = []
        private let phone: Phone
        private var isOnScreen = false

        init(
            on phone: Phone, patience: Duration = .milliseconds(50), stillness: Duration = .milliseconds(20)
        ) {
            self.phone = phone
            let own = phone.folder.appending(path: "own")
            host = DictationHost(
                directory: own, app: phone.folder.appending(path: "app"), patience: patience,
                stillness: stillness,
                tools: .init(
                    source: microphone, engine: engine, glossary: { .empty },
                    holdOn: { [weak self] in
                        self?.timesHeld += 1
                        return { self?.timesReturned += 1 }
                    }, learn: { [weak self] in self?.learned.append($0) },
                    hasNews: { [weak self] in Task { self?.look() } }))
            client = DictationClient(
                store: KeyboardStore(directory: own), privateDirectory: own.appending(path: "private"),
                urlScheme: "test", isHandoffEnabled: false, isHostHere: true,
                post: { [weak host] in host?.receive($0) })
        }

        func appear() {
            isOnScreen = true
            host.appear()
            client.appear(now: .now)
            look()
        }

        func leave() {
            isOnScreen = false
            client.disappear()
            host.leave()
        }

        /// iOS pauses it and never comes back.
        func kill() {
            isOnScreen = false
            engine.stopForGood()
        }

        func look() {
            guard isOnScreen else { return }
            let link = client.refresh(field: phone.field, now: .now, mayLearn: true) {
                phone.typed.append($0)
            }
            #expect(link == nil, "nothing opens the app")
            if states.last != client.state { states.append(client.state) }
        }

        @discardableResult
        func tap() -> DictationClient.MicAction {
            defer { look() }
            return client.tapMic(field: phone.field, now: .now)
        }

        var isRecording: Bool { if case .recording = client.state { true } else { false } }

        /// Taps, and speaks once the microphone is on.
        func dictate(seconds: Double) async {
            #expect(tap() == .started)
            await until { self.microphone.isOn }
            microphone.hear(seconds: seconds)
            await until { self.isRecording }
        }
    }

    // MARK: The normal way

    @Test func aDictationNeedsNobodyButTheKeyboard() async {
        let phone = Phone()
        let keyboard = Keyboard(on: phone)
        keyboard.appear()
        #expect(keyboard.client.state == .ready)

        await keyboard.dictate(seconds: 2)
        #expect(!phone.sounds.isEmpty, "every piece is on the disk while the user speaks")
        #expect(keyboard.tap() == .stopped)
        await until { phone.typed == ["Text"] }

        #expect(keyboard.engine.seconds == [2])
        await until { phone.results.isEmpty && phone.sounds.isEmpty && !keyboard.host.isBusy }
        #expect(keyboard.learned == ["Text"])
        #expect(keyboard.client.state == .ready)
        keyboard.look()
        #expect(phone.typed == ["Text"], "it is typed once")
    }

    /// The web page needs a moment until it hears something. A quick second tap must not be lost in it.
    @Test func aStopBeforeTheFirstSoundIsNotForgotten() async {
        let phone = Phone()
        let keyboard = Keyboard(on: phone)
        keyboard.appear()
        keyboard.tap()
        await until { keyboard.microphone.isOn }
        #expect(keyboard.client.finish(now: .now))
        await until { !keyboard.host.isBusy }
        #expect(!keyboard.microphone.isOn)
    }

    /// Otherwise the microphone would come on after the finger has gone.
    @Test func aStopBeforeTheMicrophoneIsOnLeavesItOff() async {
        let phone = Phone()
        let keyboard = Keyboard(on: phone)
        keyboard.appear()
        keyboard.tap()
        #expect(keyboard.client.finish(now: .now))
        await until { !keyboard.host.isBusy }
        #expect(keyboard.microphone.starts == 0)
        #expect(keyboard.client.state == .failed(.noSpeech))
    }

    /// The first preparation takes a minute, and Core ML cannot stop it.
    @Test func xDuringTheFirstPreparationHoldsUpNothing() async {
        let phone = Phone()
        let keyboard = Keyboard(on: phone)
        keyboard.appear()
        keyboard.engine.prepare(true)
        await keyboard.dictate(seconds: 2)
        keyboard.tap()
        await until { phone.sounds.count == 1 && !keyboard.microphone.isOn }
        #expect(keyboard.client.cancel(now: .now))
        await until { !keyboard.host.isBusy }

        await keyboard.dictate(seconds: 1)
        keyboard.tap()
        keyboard.engine.prepare(false)
        await until { phone.typed == ["Text"] }
        #expect(keyboard.engine.seconds == [1], "nobody waits for the first one any more")
    }

    /// What an ended dictation still has to report must not switch off the microphone of the next one.
    @Test func theNextDictationKeepsItsMicrophone() async throws {
        let phone = Phone()
        let keyboard = Keyboard(on: phone)
        keyboard.appear()
        for _ in 0..<5 {
            await keyboard.dictate(seconds: 60)
            keyboard.tap()
            keyboard.client.cancel(now: .now)
            await until { !keyboard.host.isBusy }
            await keyboard.dictate(seconds: 1)
            try await Task.sleep(for: .milliseconds(20))
            #expect(keyboard.microphone.isOn)
            keyboard.client.cancel(now: .now)
            await until { !keyboard.host.isBusy }
        }
    }

    /// The same for a recording that the last keyboard has left.
    @Test func aSavedRecordingThatWaitsForTheModelHoldsUpNothing() async {
        let phone = Phone()
        let first = Keyboard(on: phone)
        first.appear()
        await first.dictate(seconds: 2)
        first.kill()

        let second = Keyboard(on: phone)
        second.engine.prepare(true)
        second.appear()
        await until { second.engine.loads == 1 }
        #expect(second.client.throwAway(now: .now))
        await until { !second.host.isBusy }
        await second.dictate(seconds: 1)
        second.tap()
        second.engine.prepare(false)
        await until { phone.typed == ["Text"] }
    }

    @Test func xLeavesNothingBehind() async {
        let phone = Phone()
        let keyboard = Keyboard(on: phone)
        keyboard.appear()
        await keyboard.dictate(seconds: 2)
        #expect(keyboard.client.cancel(now: .now))
        await until { !keyboard.host.isBusy }
        #expect(phone.sounds.isEmpty)
        #expect(phone.results.isEmpty)
        #expect(!keyboard.microphone.isOn)

        await keyboard.dictate(seconds: 1)
        keyboard.tap()
        await until { phone.typed == ["Text"] }
    }

    @Test func wordsShowWhileTheUserSpeaks() async {
        let phone = Phone()
        phone.options.dictation?.showsWords = true
        phone.publish()
        let keyboard = Keyboard(on: phone)
        keyboard.appear()
        await keyboard.dictate(seconds: 2)
        await until { keyboard.client.words == "Draft" }
        keyboard.tap()
        await until { phone.typed == ["Text"] }
    }

    /// The model goes when nobody has spoken for a while, and the next chunk can be half a minute away.
    @Test func wordsComeBackAfterALongPause() async {
        let phone = Phone()
        phone.options.dictation?.showsWords = true
        phone.publish()
        let keyboard = Keyboard(on: phone)
        keyboard.appear()
        await keyboard.dictate(seconds: 2)
        await until { keyboard.client.words == "Draft" }
        keyboard.engine.letGo()
        keyboard.microphone.hear(seconds: 2)
        await until { keyboard.engine.isReady }
        keyboard.tap()
        await until { phone.typed == ["Text"] }
    }

    // MARK: What the app says

    @Test func withoutAModelItSaysSoAndOpensNothing() {
        let phone = Phone(hasModel: false)
        let keyboard = Keyboard(on: phone)
        keyboard.appear()
        #expect(keyboard.client.state == .needsSetup(.needsModel))
        #expect(keyboard.tap() == .explain)
        #expect(keyboard.microphone.starts == 0)
    }

    @Test func itFollowsWhatTheAppSays() {
        let phone = Phone(hasModel: false)
        let keyboard = Keyboard(on: phone)
        keyboard.appear()
        phone.options.dictation = DictationOptions(model: "small", removesFillers: true, showsWords: true)
        phone.options.splitsKeys = false
        phone.publish()
        keyboard.host.follow()
        keyboard.look()
        #expect(keyboard.client.state == .ready)
        #expect(keyboard.client.splitsKeys == false)
        // The folder of the model is gone.
        phone.options.dictation?.model = "other"
        phone.publish()
        keyboard.host.follow()
        keyboard.look()
        #expect(keyboard.client.state == .needsSetup(.needsModel))
    }

    /// As before the first unlock. The last choices stay, and the keyboard goes on dictating.
    @Test func filesOfTheAppThatCannotBeReadChangeNothing() async throws {
        let phone = Phone()
        let first = Keyboard(on: phone)
        first.appear()
        try Data("{".utf8).write(to: phone.folder.appending(path: "app/status.json"))
        let second = Keyboard(on: phone)
        second.appear()
        #expect(second.client.state == .ready)
        await second.dictate(seconds: 1)
        second.tap()
        await until { phone.typed == ["Text"] }
    }

    // MARK: Without a microphone

    @Test(arguments: [
        (AudioError.microphoneDenied, StatusRecord.Failure.microphoneDenied),
        (.microphoneInUse, .microphoneInUse), (.microphoneBlocked, .microphoneBlocked),
        (.microphoneUnavailable, .microphoneSilent), (.interrupted, .interrupted),
    ])
    func itSaysWhyThereIsNoMicrophone(error: AudioError, failure: StatusRecord.Failure) async {
        let phone = Phone()
        let keyboard = Keyboard(on: phone)
        keyboard.appear()
        keyboard.microphone.fail(with: error)
        #expect(keyboard.tap() == .started)
        await until { keyboard.client.state == .failed(failure) }

        // "Try again" is the same tap.
        keyboard.microphone.fail(with: nil)
        await until { !keyboard.host.isBusy }
        await keyboard.dictate(seconds: 1)
        keyboard.tap()
        await until { phone.typed == ["Text"] }
    }

    /// A call in the middle. What was said before it is written, and the user hears that it was cut.
    @Test func aCallCutsItOffAndNothingIsLost() async {
        let phone = Phone()
        let keyboard = Keyboard(on: phone)
        keyboard.appear()
        await keyboard.dictate(seconds: 2)
        keyboard.engine.hold(true)
        keyboard.microphone.end(AudioError.interrupted)
        await until { keyboard.client.wasCutOff }
        keyboard.engine.hold(false)
        await until {
            phone.typed == ["Text"] || keyboard.client.state == .resultWaiting(mayBeInserted: false)
        }
        #expect(keyboard.engine.seconds == [2])
    }

    @Test func aCutWithoutAWordIsNoLostDictation() async {
        let phone = Phone()
        let keyboard = Keyboard(on: phone)
        keyboard.engine.hearNothing()
        keyboard.appear()
        await keyboard.dictate(seconds: 2)
        keyboard.microphone.end(AudioError.interrupted)
        await until { keyboard.client.state == .failed(.interrupted) }
        #expect(phone.sounds.isEmpty)
    }

    // MARK: The keyboard goes

    @Test func afterItHasLeftTheScreenTheRecordingEndsAndItsTextWaits() async {
        let phone = Phone()
        let keyboard = Keyboard(on: phone)
        keyboard.appear()
        await keyboard.dictate(seconds: 2)
        keyboard.leave()
        keyboard.leave()
        #expect(keyboard.timesHeld == 1, "iOS can say it twice")
        #expect(
            keyboard.microphone.isOn, "an app that replaces its field takes the keyboard away for a moment")
        await until { !keyboard.host.isBusy }
        #expect(!keyboard.microphone.isOn)
        #expect(keyboard.timesReturned == 1)
        #expect(phone.sounds.isEmpty)
        #expect(phone.typed.isEmpty)
        #expect(phone.keptTexts == 1, "for a day, and not for ten minutes, because nobody has asked for it")
        // Back in the same field, it goes in by itself.
        keyboard.appear()
        #expect(phone.typed == ["Text"])
    }

    @Test func whoComesBackInTimeGoesOnSpeaking() async {
        let phone = Phone()
        let keyboard = Keyboard(on: phone, patience: .milliseconds(200))
        keyboard.appear()
        await keyboard.dictate(seconds: 1)
        keyboard.leave()
        keyboard.appear()
        #expect(keyboard.timesReturned == 1)
        try? await Task.sleep(for: .milliseconds(400))
        #expect(keyboard.microphone.isOn)
        keyboard.microphone.hear(seconds: 1)
        keyboard.tap()
        await until { phone.typed == ["Text"] }
        #expect(keyboard.engine.seconds == [2])
    }

    /// iOS ends the keyboard in the middle of a sentence. The next one writes the text without being asked.
    @Test func theNextKeyboardWritesWhatThisOneCouldNot() async {
        let phone = Phone()
        let first = Keyboard(on: phone)
        first.appear()
        await first.dictate(seconds: 2)
        first.kill()

        let second = Keyboard(on: phone)
        second.appear()
        #expect(second.client.state == .transcribing)
        await until { !second.host.isBusy }
        second.look()
        #expect(second.engine.seconds == [2])
        #expect(phone.typed == ["Text"] || second.client.state == .resultWaiting(mayBeInserted: false))
        #expect(phone.sounds.isEmpty)
    }

    /// iOS had only paused the first one. It must not write over what the second one does.
    @Test func aKeyboardThatIsNoLongerInChargeStopsWithoutAWord() async throws {
        let phone = Phone()
        let first = Keyboard(on: phone)
        first.appear()
        await first.dictate(seconds: 2)
        first.engine.hold(true)
        first.tap()

        let second = Keyboard(on: phone)
        second.engine.hold(true)
        second.appear()
        let status = phone.folder.appending(path: "own/status.json")
        let before = try Data(contentsOf: status)
        first.engine.hold(false)
        await until { !first.host.isBusy }
        #expect(try Data(contentsOf: status) == before)
        #expect(phone.results.isEmpty)
        #expect(!phone.sounds.isEmpty)

        second.engine.hold(false)
        await until { !second.host.isBusy }
        #expect(phone.results.count + phone.typed.count == 1)

        // The user is back in the first app, whose keyboard takes over again.
        first.appear()
        #expect(first.client.state != .hostSilent)
        await until { !first.host.isBusy }
        #expect(phone.typed.count <= 1)
    }

    /// The user goes to another app in the middle of a sentence, and its keyboard comes before the first one has stopped.
    @Test func whatIsSaidWhileTheNextKeyboardComesIsNotLost() async {
        let phone = Phone()
        let first = Keyboard(on: phone, patience: .seconds(30))
        first.appear()
        await first.dictate(seconds: 2)
        first.leave()

        let second = Keyboard(on: phone, stillness: .seconds(2))
        // On its way to the file while the second one starts to read it.
        first.microphone.hear(seconds: 30)
        second.appear()
        await until { !first.microphone.isOn && !first.host.isBusy }
        await until { !second.host.isBusy }
        #expect(second.engine.seconds.reduce(0, +) == 32)
        #expect(first.timesReturned == 1)
        #expect(phone.sounds.isEmpty)
    }

    /// The last words can reach the file after the next keyboard has read all of it.
    @Test func aRecordingThatStillGrowsIsReadToItsEnd() async throws {
        let phone = Phone()
        let first = Keyboard(on: phone)
        first.appear()
        await first.dictate(seconds: 2)
        first.kill()

        let second = Keyboard(on: phone, stillness: .seconds(2))
        second.appear()
        try await Task.sleep(for: .milliseconds(200))
        try phone.addToSound(seconds: 1)
        await until { !second.host.isBusy }
        #expect(second.engine.seconds.reduce(0, +) == 3)
    }

    /// iOS does not say that the first one has left. Its microphone must go off all the same.
    @Test func onlyOneKeyboardListens() async {
        let phone = Phone()
        let first = Keyboard(on: phone)
        first.appear()
        await first.dictate(seconds: 1)
        let second = Keyboard(on: phone)
        second.appear()
        first.microphone.hear(seconds: 1)
        await until { !first.microphone.isOn }
    }

    /// The first keyboard still writes when the user is back in its app, after a look at another one.
    /// The second one has started to write it, or not yet.
    @Test(arguments: [false, true]) func thereAndBackAgainTheTextStillComes(hasStarted: Bool) async {
        let phone = Phone()
        let first = Keyboard(on: phone)
        first.appear()
        await first.dictate(seconds: 2)
        first.engine.hold(true)
        first.tap()
        await until { !first.microphone.isOn }
        first.leave()
        let second = Keyboard(on: phone)
        second.engine.hold(true)
        second.appear()
        if hasStarted { await until { phone.sounds.contains { $0.hasSuffix(".tried") } } }
        second.leave()
        first.appear()
        #expect(first.host.isBusy)
        first.engine.hold(false)
        await until { phone.sounds.isEmpty && !first.host.isBusy }
        first.look()
        #expect(phone.typed == ["Text"] || first.client.state == .resultWaiting(mayBeInserted: false))
    }

    /// The same, and the user leaves once more before the first keyboard has noticed anything. It needs time from iOS for the
    /// recording that it starts anew.
    @Test func whoStartsAnewOffTheScreenHasTimeForIt() async {
        let phone = Phone()
        let first = Keyboard(on: phone)
        first.appear()
        await first.dictate(seconds: 2)
        first.engine.hold(true)
        first.tap()
        await until { first.engine.calls == 1 }
        first.leave()
        let second = Keyboard(on: phone)
        second.engine.hold(true)
        second.appear()
        second.leave()
        first.appear()
        first.leave()
        await until { first.engine.calls == 2 }
        #expect(first.timesHeld - first.timesReturned == 1)
        #expect(phone.sounds.count == 1, "no mark, because iOS may end it any time out here")
        first.engine.hold(false)
        await until { !first.host.isBusy }
        #expect(first.timesHeld == first.timesReturned)
        #expect(phone.sounds.isEmpty)
    }

    /// Live words that are ready after the next keyboard has taken over must not end the recording at once.
    @Test func liveWordsDoNotCutTheEndOff() async throws {
        let phone = Phone()
        phone.options.dictation?.showsWords = true
        phone.publish()
        let first = Keyboard(on: phone, patience: .seconds(30))
        first.appear()
        first.microphone.isSlow(true)
        first.engine.hold(true)
        await first.dictate(seconds: 2)
        await until { first.engine.calls == 1 }
        first.leave()

        let second = Keyboard(on: phone, stillness: .seconds(2))
        second.appear()
        first.engine.hold(false)
        await until { first.engine.seconds.count == 1 }
        try await Task.sleep(for: .milliseconds(50))
        first.microphone.hear(seconds: 1)
        try await Task.sleep(for: .milliseconds(50))
        first.microphone.end(nil)
        await until { !first.host.isBusy && !second.host.isBusy }
        #expect(second.engine.seconds.reduce(0, +) == 3)
    }

    /// The app has said something to all keyboards, and an old one wakes up with it.
    @Test func onlyTheOneInChargeFollowsTheApp() async throws {
        let phone = Phone()
        let first = Keyboard(on: phone)
        first.appear()
        let second = Keyboard(on: phone)
        second.appear()
        await second.dictate(seconds: 1)
        phone.options.splitsKeys = false
        phone.publish()
        first.host.follow()
        second.look()
        #expect(second.isRecording)
        second.tap()
        await until { phone.typed == ["Text"] }
    }

    /// Perhaps writing the text is what ends the keyboard. Then only the user starts it again.
    @Test func aTextThatEndsTheKeyboardIsNotWrittenAgainAndAgain() async {
        let phone = Phone()
        let first = Keyboard(on: phone)
        first.appear()
        await first.dictate(seconds: 2)
        first.kill()
        let second = Keyboard(on: phone)
        second.engine.hold(true)
        second.appear()
        await until { phone.sounds.contains { $0.hasSuffix(".tried") } }
        second.kill()

        let third = Keyboard(on: phone)
        third.appear()
        #expect(!third.host.isBusy)
        #expect(third.client.state == .soundWaiting)
        #expect(third.client.getText(now: .now) == .fetching)
        await until { phone.sounds.isEmpty && !third.host.isBusy }
        third.look()
        #expect(phone.typed == ["Text"] || third.client.state == .resultWaiting(mayBeInserted: false))
    }

    /// The mark says that a keyboard has ended. One that lives and has failed leaves none, and neither does it take away that
    /// of another one.
    @Test func onlyAKeyboardThatEndsLeavesAMark() async {
        let phone = Phone()
        let first = Keyboard(on: phone)
        first.appear()
        await first.dictate(seconds: 2)
        first.kill()
        let second = Keyboard(on: phone)
        second.engine.failToWrite(with: Broken())
        second.appear()
        await until { !second.host.isBusy }
        #expect(phone.sounds.count == 1, "the recording alone")

        second.engine.failToWrite(with: nil)
        second.engine.hold(true)
        second.appear()
        await until { phone.sounds.count == 2 }
        let third = Keyboard(on: phone)
        third.engine.hold(true)
        third.engine.loadOnlyIfAsked()
        third.appear()
        second.engine.hold(false)
        await until { !second.host.isBusy }
        #expect(phone.sounds.count == 2, "the mark is no longer that of the second one")
    }

    // MARK: Anything, in any order

    /// The user speaks, stops, goes to another app and comes back, while iOS ends keyboards, calls come in and the model
    /// fails or is gone. Whatever happens: what the keyboard has heard is typed once, unless the user gave it up.
    @Test(arguments: 0..<4 as Range<UInt64>)
    func noDictationGetsLostOrIsTypedTwice(batch: UInt64) async {
        var dictations = 0
        // Ten of each are enough every time. After a change to the host, try some hundreds.
        for seed in (batch * 1_000)..<(batch * 1_000 + 10) {
            var walk = Walk(seed: seed)
            for _ in 0..<40 { await walk.step() }
            await walk.end()
            dictations += walk.latest
        }
        #expect(dictations > 10, "a test in which nobody dictates proves nothing")
    }

    @MainActor
    private struct Walk {
        let phone = Phone()
        private var keyboards: [Keyboard] = []
        private var visible: Keyboard
        private var random: SplitMix
        private let seed: UInt64
        private var trace: [Int] = []
        /// The keyboard has said that it listens.
        private var heard: Set<String> = []
        private var givenUp: Set<String> = []
        private(set) var latest = 0
        private var isFailing = false
        private var model: DictationOptions {
            DictationOptions(model: "small", removesFillers: true, showsWords: seed % 2 == 0)
        }

        init(seed: UInt64) {
            self.seed = seed
            random = SplitMix(state: seed)
            visible = Self.keyboard(on: phone)
            keyboards = [visible]
            visible.appear()
        }

        private static func keyboard(on phone: Phone) -> Keyboard {
            let keyboard = Keyboard(on: phone, patience: .milliseconds(5), stillness: .milliseconds(5))
            keyboard.engine.nameDictations()
            return keyboard
        }

        private var name: String { "Text \(latest)" }
        private var place: Comment { "seed \(seed), steps \(trace)" }

        mutating func step() async {
            let step = Int.random(in: 0..<20, using: &random)
            trace.append(step)
            switch step {
            case 0...5: await tap()
            case 6: if visible.isRecording { visible.microphone.hear(dictation: latest) }
            case 7: if visible.client.cancel(now: .now) { givenUp.insert(name) }
            case 8: visible.microphone.end(AudioError.interrupted)
            case 9:
                visible.leave()
                if Bool.random(using: &random) { await rest() }
                visible.appear()
            case 10, 11: await changeApp()
            case 12: replaceVisible(at: keyboards.firstIndex { $0 === visible }!)
            case 13:
                visible.engine.fail(with: isFailing ? nil : KeyboardEngineError.noMemory)
                isFailing.toggle()
            case 14, 15:
                guard phone.options.dictation == nil || Int.random(in: 0..<3, using: &random) == 0 else {
                    break
                }
                phone.options.dictation = phone.options.dictation == nil ? model : nil
                phone.publish()
                visible.host.follow()
            case 16: visible.client.putAside(now: .now)
            case 17: takeWhatIsOffered(by: visible)
            case 18:
                if Int.random(in: 0..<3, using: &random) == 0, visible.client.throwAway(now: .now) {
                    givenUp.insert(name)
                }
            default: await rest()
            }
            visible.look()
            #expect(Set(phone.typed).count == phone.typed.count, place)
        }

        private mutating func tap() async {
            // An ordinary text that waits in another field may be replaced. Every other one may not.
            let isReplaceable =
                if case .resultWaiting = visible.client.state { !visible.client.holdsDictation } else {
                    false
                }
            let starts = visible.microphone.starts
            switch visible.tap() {
            case .started:
                if isReplaceable { givenUp.insert(name) }
                latest += 1
                let keyboard = visible
                // The dictation before may still be letting go of the microphone.
                await until { keyboard.microphone.starts > starts || !keyboard.host.isBusy }
                keyboard.microphone.hear(dictation: latest)
                await until(place) { keyboard.isRecording || !keyboard.host.isBusy }
                if keyboard.isRecording { heard.insert(name) }
            case .cancelled: givenUp.insert(name)
            default: break
            }
        }

        private func takeWhatIsOffered(by keyboard: Keyboard) {
            switch keyboard.client.state {
            case .soundWaiting: _ = keyboard.client.getText(now: .now)
            case .resultWaiting:
                keyboard.client.insertWaitingResult(now: .now, mayLearn: true) { phone.typed.append($0) }
            default: break
            }
        }

        private func rest() async { try? await Task.sleep(for: .milliseconds(20)) }

        /// Each app has a keyboard of its own, which iOS keeps for a while.
        private mutating func changeApp() async {
            visible.leave()
            if Bool.random(using: &random) { await rest() }
            if keyboards.count < 2 { keyboards.append(Self.keyboard(on: phone)) }
            visible = keyboards.first { $0 !== visible }!
            if Bool.random(using: &random) { phone.field = UUID() }
            visible.appear()
        }

        /// iOS ends the process. Nothing in it goes on.
        private mutating func replaceVisible(at index: Int) {
            visible.kill()
            visible = Self.keyboard(on: phone)
            keyboards[index] = visible
            visible.appear()
        }

        /// The user comes back to a keyboard that works, and takes what it offers.
        mutating func end() async {
            phone.options.dictation = model
            phone.publish()
            for keyboard in keyboards { keyboard.engine.fail(with: nil) }
            visible.leave()
            await rest()
            let last = Self.keyboard(on: phone)
            last.appear()
            // The text of a recording comes with the first, and is typed with the second.
            for _ in 0..<2 {
                await until { !last.host.isBusy }
                last.look()
                takeWhatIsOffered(by: last)
            }
            #expect(Set(phone.typed).count == phone.typed.count, place)
            let lost = heard.subtracting(givenUp).subtracting(phone.typed)
            #expect(lost.isEmpty, "\(place), lost \(lost)")
            #expect(phone.sounds.isEmpty, place)
        }
    }

    // MARK: The model

    @Test func whenTheModelFailsTheRecordingStaysForTheNextTime() async {
        let phone = Phone()
        let keyboard = Keyboard(on: phone)
        keyboard.engine.fail(with: KeyboardEngineError.noMemory)
        keyboard.appear()
        await keyboard.dictate(seconds: 2)
        keyboard.tap()
        await until { keyboard.client.state == .soundWaiting }
        #expect(phone.sounds.count == 1, "the recording, and no mark that it was tried")

        keyboard.engine.fail(with: nil)
        await until { !keyboard.host.isBusy }
        keyboard.appear()
        await until { !keyboard.host.isBusy && phone.sounds.isEmpty }
        keyboard.look()
        #expect(phone.typed == ["Text"] || keyboard.client.state == .resultWaiting(mayBeInserted: false))
    }

    /// Perhaps loading the model is what ends the keyboard.
    @Test func aModelThatEndsTheKeyboardIsLoadedOnlyIfTheUserAsks() async {
        let phone = Phone()
        let first = Keyboard(on: phone)
        first.appear()
        await first.dictate(seconds: 2)
        first.kill()
        let second = Keyboard(on: phone)
        second.engine.loadOnlyIfAsked()
        second.appear()
        #expect(!second.host.isBusy)
        #expect(second.client.state == .soundWaiting)
        #expect(second.client.stopped?.stage == .recording(.ask))
        #expect(second.client.getText(now: .now) == .fetching)
        await until { phone.sounds.isEmpty && !second.host.isBusy }
    }

    /// The model was deleted meanwhile. No button may promise a text, and once there is a model, nobody has to ask.
    @Test func aRecordingWithoutAModelWaitsForOne() async {
        let phone = Phone()
        let first = Keyboard(on: phone)
        first.appear()
        await first.dictate(seconds: 2)
        first.kill()
        let model = phone.options.dictation
        phone.options.dictation = nil
        phone.publish()
        let second = Keyboard(on: phone)
        second.appear()
        #expect(second.client.state == .soundWaiting)
        #expect(second.client.stopped?.stage == .recording(.needsModel))

        phone.options.dictation = model
        phone.publish()
        second.host.follow()
        await until { phone.sounds.isEmpty && !second.host.isBusy }
        second.look()
        #expect(phone.typed == ["Text"] || second.client.state == .resultWaiting(mayBeInserted: false))
    }

    /// A long one does not fit into the memory of a keyboard at once.
    @Test func aLongSavedRecordingIsReadBitByBit() async throws {
        let phone = Phone()
        let first = Keyboard(on: phone)
        first.appear()
        await first.dictate(seconds: 200)
        await until { first.engine.seconds.count >= 3 && phone.savedSeconds == 200 }
        first.kill()

        let second = Keyboard(on: phone)
        second.appear()
        await until { !second.host.isBusy }
        #expect(second.engine.seconds.reduce(0, +) == 200, "every second, and none twice")
    }

    @Test func theProcessorTakesNoMoreThanItCanWrite() async throws {
        let engine = Engine()
        engine.hold(true)
        let processor = DictationProcessor { try await engine.transcribe($0, isDraft: false) }
        let second = (0..<16_000).map { 0.2 * sin(Float($0) / 10) }
        let taken = Mutex(0)
        let reading = Task {
            for _ in 0..<200 {
                processor.append(second)
                taken.withLock { $0 += 1 }
                await processor.waitForRoom()
            }
        }
        await until { taken.withLock { $0 } >= 50 }
        try await Task.sleep(for: .milliseconds(300))
        #expect(taken.withLock { $0 } < 80, "two chunks of 28 seconds, and no more")
        engine.hold(false)
        await reading.value
        _ = try await processor.finish(formatter: TranscriptFormatter(removesFillers: false))
        #expect(engine.seconds.reduce(0, +) == 200)
    }

    /// Otherwise the one who reads would wait for ever.
    @Test func afterAFailureNobodyWaitsForRoom() async {
        let processor = DictationProcessor { _ in throw Broken() }
        for _ in 0..<3 { processor.append([Float](repeating: 0.2, count: 16_000 * 28)) }
        await processor.waitForRoom()
        await #expect(throws: Broken.self) {
            try await processor.finish(formatter: TranscriptFormatter(removesFillers: false))
        }
    }
}

@MainActor
private func until(
    _ place: Comment = "it never came to this", _ isTrue: @MainActor () -> Bool,
    sourceLocation: SourceLocation = #_sourceLocation
) async {
    // Long, because a busy machine can need it, and nobody waits for it on any other.
    let end = ContinuousClock.now + .seconds(30)
    while !isTrue(), .now < end { try? await Task.sleep(for: .milliseconds(2)) }
    #expect(isTrue(), place, sourceLocation: sourceLocation)
}

private struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var number = (state ^ (state >> 30)) &* 0xBF58_476D_1CE4_E5B9
        number = (number ^ (number >> 27)) &* 0x94D0_49BB_1331_11EB
        return number ^ (number >> 31)
    }
}
