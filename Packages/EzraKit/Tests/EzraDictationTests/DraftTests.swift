import EzraAudio
import EzraFormatting
import Foundation
import Synchronization
import Testing

@testable import EzraDictation

/// Different in every sample, so that lost, repeated or changed audio shows.
private func speech(seconds: Int) -> [Float] {
    (0..<16_000 * seconds).map { 0.3 * (0.5 + 0.5 * Float($0 % 15_991) / 15_991) }
}
private let pause = [Float](repeating: 0.000_1, count: 16_000)

/// Fluent speech in which each second has a number. A made-up model hears one word for each.
private enum CountedSpeech {
    static func second(_ number: Int) -> [Float] {
        var samples = [Float](repeating: 0.1, count: 16_000)
        samples[8_000] = 0.2 + Float(number) / 1_000
        return samples
    }

    static func words(in audio: PCM16kMono) -> [Int] {
        audio.samples.filter { $0 > 0.19 }.map { Int((($0 - 0.2) * 1_000).rounded()) }
    }

    /// Such as "7? 8?", so that a test can tell the words of a draft from finished ones.
    static func draft(of audio: PCM16kMono) -> String {
        words(in: audio).map { "\($0)?" }.joined(separator: " ")
    }

    static func chunk(of audio: PCM16kMono) -> String {
        words(in: audio).map(String.init).joined(separator: " ")
    }

    /// The numbers in a text that is shown.
    static func numbers(in text: String) -> [Int] {
        text.split(separator: " ").compactMap { Int($0.replacing("?", with: "")) }
    }
}

/// Tests that wait until what they look at is as they want it.
private struct Waiters<Value> {
    private var waiting:
        [(isDone: @Sendable (Value) -> Bool, continuation: CheckedContinuation<Void, Never>)] = []

    mutating func add(
        _ continuation: CheckedContinuation<Void, Never>, until isDone: @escaping @Sendable (Value) -> Bool
    ) {
        waiting.append((isDone, continuation))
    }

    mutating func look(at value: Value) {
        for waiter in waiting where waiter.isDone(value) { waiter.continuation.resume() }
        waiting.removeAll { $0.isDone(value) }
    }
}

/// Drafts and final chunks together, as the app runs them. The tests wait for what happens, and not for time.
@Suite final class DraftTests {
    private struct EngineBroke: Error {}

    /// A draft that nobody stops never ends, and then the whole run would hang without a word. `.timeLimit` does not
    /// help, because it only cancels the test.
    private let watchdog = Task { [test = Test.current?.name ?? "a test"] in
        try await Task.sleep(for: .seconds(60))
        fatalError("\(test) hangs")
    }

    deinit { watchdog.cancel() }

    /// Stands in for the speech model, and writes down what it was asked to do.
    private actor Model {
        enum Run: Equatable {
            case chunk(Duration)
            case draft(Duration)

            var isDraft: Bool { if case .draft = self { true } else { false } }
        }

        private(set) var runs: [Run] = []
        private(set) var chunks: [PCM16kMono] = []
        private(set) var mostAtOnce = 0
        private var running = 0
        /// The last samples that each draft had.
        private var ends: [ArraySlice<Float>] = []
        private var waiters = Waiters<[ArraySlice<Float>]>()
        private let duringDraft: @Sendable (Int) async throws -> Void

        /// - Parameter duringDraft: gets the number of the draft, counted from 1. Without it, drafts end at once.
        init(duringDraft: @escaping @Sendable (Int) async throws -> Void = { _ in }) {
            self.duringDraft = duringDraft
        }

        private func begin(_ run: Run) {
            runs.append(run)
            running += 1
            mostAtOnce = max(mostAtOnce, running)
        }

        /// The answer depends on every sample.
        func transcribe(_ audio: PCM16kMono) -> Transcript {
            begin(.chunk(audio.duration))
            defer { running -= 1 }
            chunks.append(audio)
            return Transcript(text: "Words \(audio.samples.hashValue).")
        }

        /// Its answer says how long the audio was.
        func draft(_ audio: PCM16kMono) async throws -> Transcript {
            begin(.draft(audio.duration))
            defer { running -= 1 }
            ends.append(audio.samples.suffix(100))
            waiters.look(at: ends)
            try await duringDraft(ends.count)
            return Transcript(text: " Draft of \(audio.duration / .seconds(1)) s. [BLANK_AUDIO]")
        }

        private func untilDrafts(_ isDone: @escaping @Sendable ([ArraySlice<Float>]) -> Bool) async {
            guard !isDone(ends) else { return }
            await withCheckedContinuation { waiters.add($0, until: isDone) }
        }

        /// Returns once this many drafts have started.
        func untilDraft(_ count: Int) async { await untilDrafts { $0.count >= count } }

        /// Returns once a draft had all audio up to these samples.
        func untilDraft(endingWith piece: [Float]) async {
            await untilDrafts { $0.contains { $0.elementsEqual(piece.suffix(100)) } }
        }
    }

    /// Counts how often drafts asked, and lets a test wait for it.
    private actor Permissions {
        private(set) var asked = 0
        private var waiters = Waiters<Int>()
        private let answer: @Sendable (Int) async -> Drafts.Permission

        /// - Parameter answer: gets the number of the question, counted from 1.
        init(_ answer: @escaping @Sendable (Int) async -> Drafts.Permission) { self.answer = answer }

        func ask() async -> Drafts.Permission {
            asked += 1
            waiters.look(at: asked)
            return await answer(asked)
        }

        func untilAsked(_ count: Int) async {
            guard asked < count else { return }
            await withCheckedContinuation { waiters.add($0) { $0 >= count } }
        }
    }

    /// Where the words go. It keeps everything it was told.
    private actor Panel {
        private(set) var texts: [String?] = []
        private var waiters = Waiters<[String?]>()

        func show(_ text: String?) {
            texts.append(text)
            waiters.look(at: texts)
        }

        func until(_ isDone: @escaping @Sendable ([String?]) -> Bool) async {
            guard !isDone(texts) else { return }
            await withCheckedContinuation { waiters.add($0, until: isDone) }
        }

        /// Returns once the words have ended.
        func untilEnd() async { await until { $0.contains(nil) } }
    }

    /// Far longer than any of these tests takes, so that waiting for its end shows.
    private static let veryLong = Duration.seconds(20)

    /// A step of the model that has started goes on after a cancellation.
    private static func oneMoreStep() async {
        await Task { try? await Task.sleep(for: .milliseconds(50)) }.value
    }

    /// Most tests are not about slow drafts, and the Mac that runs them may be slow.
    private let patient = DraftHealth(longestDraft: DraftTests.veryLong, longestStop: DraftTests.veryLong)
    private static let fast: DraftPace = {
        var pace = DraftPace()
        pace.newAudio = .milliseconds(100)
        pace.shortestRest = .zero
        pace.restShare = 0
        pace.nextQuestion = .milliseconds(1)
        return pace
    }()

    private func processor(
        _ model: Model, _ permissions: Permissions = .init { _ in .now(isInFront: true) },
        previous: Task<Void, Never>? = nil, withDrafts: Bool = true, health: DraftHealth? = nil,
        panel: Panel = .init()
    ) -> DictationProcessor {
        let drafts = Drafts(
            pace: Self.fast, health: health ?? patient, permission: { await permissions.ask() },
            transcribe: { try await model.draft($0) }, show: { await panel.show($0) })
        return DictationProcessor(previous: previous, drafts: withDrafts ? drafts : nil) {
            await model.transcribe($0)
        }
    }

    private let formatter = TranscriptFormatter(removesFillers: false)

    // MARK: The final text

    /// Catches drafts that take, cut or change the audio of the final text.
    @Test func draftsDoNotChangeTheFinalText() async throws {
        let audio = speech(seconds: 17) + pause + speech(seconds: 40) + pause + pause + speech(seconds: 3)
        let plainModel = Model()
        let plain = DictationProcessor { await plainModel.transcribe($0) }
        plain.append(audio)
        let expected = try await plain.finish(formatter: formatter)
        #expect(plain.draftSummary == nil)

        let model = Model()
        let panel = Panel()
        let drafted = processor(model, panel: panel)
        for start in stride(from: 0, to: audio.count, by: 24_321) {
            let piece = Array(audio[start..<min(start + 24_321, audio.count)])
            drafted.append(piece)
            // So that a draft runs between all pieces. There is none for a pause.
            if piece.suffix(100).allSatisfy({ $0 > 0.1 }) { await model.untilDraft(endingWith: piece) }
        }
        let result = try await drafted.finish(formatter: formatter)
        #expect(result.text == expected.text)
        #expect(result.transcript == expected.transcript)
        #expect(await model.chunks == plainModel.chunks)
        #expect(await model.chunks.count == 4)
        #expect(await model.runs.count(where: \.isDraft) > 10)
        #expect(await panel.texts.contains { $0?.contains("Draft of") == true })
        #expect(await model.mostAtOnce == 1)
    }

    /// Catches drafts that wait for a finished chunk, which comes after 15 seconds at the earliest.
    @Test func draftsComeBeforeTheFirstCut() async throws {
        let model = Model()
        let processor = processor(model)
        processor.append(speech(seconds: 3))
        await model.untilDraft(1)
        #expect(await model.runs == [.draft(.seconds(3))])
        processor.cancel()
    }

    /// Catches a `finish` that lets the draft run to its end. This one ends only when it is cancelled.
    @Test func theTickDoesNotWaitForADraft() async throws {
        let model = Model { _ in try await Task.sleep(for: Self.veryLong) }
        let processor = processor(model)
        processor.append(speech(seconds: 3))
        await model.untilDraft(1)
        let result = try await processor.finish(formatter: formatter)
        #expect(result.text.hasPrefix("Words"))
        #expect(await model.runs == [.draft(.seconds(3)), .chunk(.seconds(3))])
        let summary = try #require(processor.draftSummary)
        #expect(summary.drafts.isEmpty && summary.failures.isEmpty)
        #expect(summary.stopAtTick != nil && summary.stopAtTick == summary.longestStop)
    }

    /// Catches a final chunk that starts right after the cancellation, while the model still ends its step.
    @Test func neverTwoTranscriptionsAtOnce() async throws {
        let model = Model { _ in
            do { try await Task.sleep(for: Self.veryLong) } catch { await Self.oneMoreStep() }
        }
        let processor = processor(model)
        processor.append(speech(seconds: 3))
        await model.untilDraft(1)
        // A draft runs at the cut, and another one at the tick.
        processor.append(speech(seconds: 13) + pause + speech(seconds: 1))
        await model.untilDraft(2)
        _ = try await processor.finish(formatter: formatter)
        #expect(await model.runs.map(\.isDraft) == [true, false, true, false])
        #expect(await model.mostAtOnce == 1)
        let summary = try #require(processor.draftSummary)
        #expect(try #require(summary.stopAtTick) >= .milliseconds(50))
        #expect(try #require(summary.longestStop) >= .milliseconds(50))
    }

    /// Catches a draft that starts although a chunk waits, or after the tick. It would hold the final text up for
    /// at least one step. The permission comes at the worst moment: when the draft has just been cancelled.
    @Test(arguments: [true, false]) func theFinalTextComesFirst(isAtCut: Bool) async throws {
        let model = Model()
        let permissions = Permissions { _ in
            try? await Task.sleep(for: Self.veryLong)
            return .now(isInFront: true)
        }
        let processor = processor(model, permissions)
        processor.append(speech(seconds: 3))
        await permissions.untilAsked(1)
        if isAtCut {
            processor.append(speech(seconds: 13) + pause + speech(seconds: 1))
            await permissions.untilAsked(2)
        }
        _ = try await processor.finish(formatter: formatter)
        #expect(await model.runs.map(\.isDraft) == (isAtCut ? [false, false] : [false]))
        #expect(processor.draftSummary == DraftSummary(), "nothing ran, so nothing had to be stopped")
    }

    // MARK: Drafts that go wrong

    /// Catches an error of a draft that reaches `finish`, and a description of it that gets out.
    @Test func aFailedDraftDoesNotFailTheDictation() async throws {
        let model = Model { _ in
            throw CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "secret words"])
        }
        let processor = processor(model)
        processor.append(speech(seconds: 1))
        await model.untilDraft(1)
        processor.append(speech(seconds: 1))
        await model.untilDraft(2)
        processor.append(speech(seconds: 1))
        #expect(try await processor.finish(formatter: formatter).text.hasPrefix("Words"))
        #expect(await model.runs.last == .chunk(.seconds(3)))
        #expect(processor.draftSummary?.drafts == [])
        #expect(processor.draftSummary?.failures.first == "NSCocoaErrorDomain 4")
    }

    /// Catches drafts that end at the second cut because Core ML threw its own error after a cancellation.
    @Test func aDraftThatFailsAfterItsCancellationIsNoFailure() async throws {
        let model = Model { number in
            guard number < 3 else { return }
            do { try await Task.sleep(for: Self.veryLong) } catch { throw EngineBroke() }
        }
        let processor = processor(model)
        processor.append(speech(seconds: 3))
        for draft in 1...2 {
            await model.untilDraft(draft)
            processor.append(speech(seconds: 13) + pause + speech(seconds: 3))
        }
        await model.untilDraft(3)
        _ = try await processor.finish(formatter: formatter)
        #expect(processor.draftSummary?.failures == [])
    }

    // MARK: What is shown

    /// Catches words that arrive raw, late, twice, or not at all on the way from the model to the panel, and words that
    /// go back at the cuts, of which 40 seconds of fluent speech have one for the final text and several for pieces.
    @Test func wordsNeverGoBackInFluentSpeech() async throws {
        let panel = Panel()
        let drafts = Drafts(
            pace: Self.fast, health: patient, permission: { .now(isInFront: false) },
            transcribe: { Transcript(text: " \(CountedSpeech.draft(of: $0)) [BLANK_AUDIO]") },
            show: { await panel.show($0) })
        let processor = DictationProcessor(drafts: drafts) {
            Transcript(text: " \(CountedSpeech.chunk(of: $0)) ")
        }
        for number in 1...40 {
            processor.append(CountedSpeech.second(number))
            await panel.until { CountedSpeech.numbers(in: ($0.last ?? "") ?? "").last == number }
        }
        let result = try await processor.finish(formatter: formatter)
        #expect(result.text == (1...40).map(String.init).joined(separator: " "))
        let texts = await panel.texts.map { CountedSpeech.numbers(in: $0 ?? "") }
        for (text, next) in zip(texts, texts.dropFirst()) {
            #expect(next.count >= text.count)
            #expect(next == Array(1...next.count))
        }
        let expected = (1...40).map { $0 <= 23 ? "\($0)" : "\($0)?" }.joined(separator: " ")
        #expect(await panel.texts.last == expected, "the chunk ends at 23 seconds")
    }

    /// Catches a tick that waits until the words are on screen, and words that come after it.
    @Test func theTickDoesNotWaitForThePanel() async throws {
        let (untilLetGo, letGo) = AsyncStream.makeStream(of: Void.self)
        let model = Model()
        let panel = Panel()
        let drafts = Drafts(
            pace: Self.fast, health: patient, permission: { .now(isInFront: true) },
            transcribe: { try await model.draft($0) },
            show: {
                await panel.show($0)
                for await _ in untilLetGo {}
            })
        let processor = DictationProcessor(drafts: drafts) { await model.transcribe($0) }
        processor.append(speech(seconds: 1))
        await panel.until { $0.count == 1 }
        // The words of the second draft have to wait. The third one starts only after they are there.
        processor.append(speech(seconds: 1))
        await model.untilDraft(2)
        processor.append(speech(seconds: 1))
        await model.untilDraft(3)
        #expect(try await processor.finish(formatter: formatter).text.hasPrefix("Words"))
        letGo.finish()
        await Self.oneMoreStep()
        #expect(await panel.texts == ["Draft of 1.0 s."])
    }

    /// Catches words that stand still for the rest of the dictation, words that come back, and a phone that is asked
    /// again and again.
    @Test func whenDraftsEndTheWordsEnd() async throws {
        let model = Model()
        let panel = Panel()
        let permissions = Permissions { $0 == 1 ? .now(isInFront: true) : .never }
        let processor = processor(model, permissions, panel: panel)
        processor.append(speech(seconds: 1))
        await panel.until { $0.count == 1 }
        processor.append(speech(seconds: 1))
        await panel.untilEnd()
        processor.append(speech(seconds: 14) + pause + speech(seconds: 1))
        #expect(try await processor.finish(formatter: formatter).text.contains(" Words"), "two chunks")
        #expect(await panel.texts == ["Draft of 1.0 s.", nil])
        #expect(await permissions.asked == 2)
    }

    /// Catches a panel that looks alive although nothing more is transcribed.
    @Test func whenAChunkFailsTheWordsEnd() async throws {
        let model = Model()
        let panel = Panel()
        let drafts = Drafts(
            pace: Self.fast, health: patient, permission: { .now(isInFront: true) },
            transcribe: { try await model.draft($0) }, show: { await panel.show($0) })
        let processor = DictationProcessor(drafts: drafts) { _ in throw EngineBroke() }
        processor.append(speech(seconds: 1))
        await panel.until { $0.count == 1 }
        processor.append(speech(seconds: 15) + pause)
        await panel.untilEnd()
        await #expect(throws: EngineBroke.self) { try await processor.finish(formatter: formatter) }
    }

    // MARK: From one dictation to the next

    /// Catches an iPhone that is too slow for drafts and never finds out, because every short dictation ends before its
    /// first draft does.
    @Test func aSlowDraftCountsAlsoWhenItWasCancelled() async throws {
        let health = DraftHealth(longestDraft: .milliseconds(20), longestStop: Self.veryLong)
        let model = Model { _ in try await Task.sleep(for: Self.veryLong) }
        for dictation in 1...2 {
            #expect(health.end == nil)
            let processor = processor(model, health: health)
            processor.append(speech(seconds: 1))
            await model.untilDraft(dictation)
            await Self.oneMoreStep()
            _ = try await processor.finish(formatter: formatter)
        }
        #expect(health.end == .slow)
    }

    /// Catches a wait at the tick that comes back in every dictation, also when X ended the one that showed it.
    @Test(arguments: [true, false]) func aDraftThatIsSlowToStopIsTheLast(endsWithX: Bool) async throws {
        let health = DraftHealth(longestDraft: Self.veryLong, longestStop: .milliseconds(10))
        let model = Model { _ in
            do { try await Task.sleep(for: Self.veryLong) } catch { await Self.oneMoreStep() }
        }
        let first = processor(model, health: health)
        first.append(speech(seconds: 1))
        await model.untilDraft(1)
        if endsWithX { first.cancel() } else { _ = try await first.finish(formatter: formatter) }

        let panel = Panel()
        let second = processor(model, previous: first.modelIsFree, health: health, panel: panel)
        second.append(speech(seconds: 1))
        await panel.untilEnd()
        _ = try await second.finish(formatter: formatter)
        #expect(await model.runs.count(where: \.isDraft) == 1)
        #expect(second.draftSummary?.end == .slowToStop)
        #expect(await panel.texts == [nil])
    }

    /// Catches words that end in the middle of a dictation only once the next chunk is done, and drafts that go on.
    @Test func aDraftThatIsSlowToStopAtACutEndsTheWords() async throws {
        let health = DraftHealth(longestDraft: Self.veryLong, longestStop: .milliseconds(10))
        let (untilLetGo, letGo) = AsyncStream.makeStream(of: Void.self)
        let panel = Panel()
        let model = Model { _ in
            do { try await Task.sleep(for: Self.veryLong) } catch { await Self.oneMoreStep() }
        }
        let drafts = Drafts(
            pace: Self.fast, health: health, permission: { .now(isInFront: true) },
            transcribe: { try await model.draft($0) }, show: { await panel.show($0) })
        let processor = DictationProcessor(drafts: drafts) { audio in
            for await _ in untilLetGo {}
            return await model.transcribe(audio)
        }
        processor.append(speech(seconds: 1))
        await model.untilDraft(1)
        processor.append(speech(seconds: 15) + pause)
        await panel.untilEnd()
        letGo.finish()
        _ = try await processor.finish(formatter: formatter)
        #expect(await model.runs.count(where: \.isDraft) == 1)
    }

    /// Catches live words that never come back after a warm day.
    @Test func heatEndsThemForThisDictationOnly() async throws {
        let health = DraftHealth()
        let model = Model()
        let panel = Panel()
        let hot = processor(model, .init { _ in .never }, health: health, panel: panel)
        hot.append(speech(seconds: 1))
        await panel.untilEnd()
        hot.cancel()
        let cool = processor(model, health: health)
        cool.append(speech(seconds: 1))
        await model.untilDraft(1)
        cool.cancel()
    }

    /// Catches a dictation that goes on at the pace of its first second while the iPhone heats up.
    @Test func thePaceFollowsTheHeatDuringADictation() async throws {
        let model = Model()
        // Cool after the first draft, and hot after the second.
        let asked = Mutex(0)
        let heat: @Sendable () -> ProcessInfo.ThermalState = {
            asked.withLock { count in
                count += 1
                return count == 1 ? .nominal : .serious
            }
        }
        var pace = Self.fast
        // However short a draft is, this rest is longer than the test.
        pace.warmRestShare = 1_000_000_000
        let drafts = Drafts(
            pace: pace, health: patient, permission: { .now(isInFront: true) },
            transcribe: { try await model.draft($0) }, show: { _ in }, heat: heat)
        let processor = DictationProcessor(drafts: drafts) { await model.transcribe($0) }
        processor.append(speech(seconds: 1))
        await model.untilDraft(1)
        processor.append(speech(seconds: 1))
        await model.untilDraft(2)
        processor.append(speech(seconds: 1))
        try await Task.sleep(for: .milliseconds(200))
        #expect(await model.runs.count(where: \.isDraft) == 2)
        processor.cancel()
    }

    /// Catches words that fall further and further behind the voice on a hot iPhone, because the model rests although
    /// it has only finished a piece that nobody speaks any more.
    @Test func onAHotPhoneTheNewestWordsDoNotWaitForALongRest() async throws {
        let model = Model()
        var pace = Self.fast
        // However short a draft is, this rest is longer than the test.
        pace.warmRestShare = 1_000_000_000
        let drafts = Drafts(
            pace: pace, health: patient, permission: { .now(isInFront: true) },
            transcribe: { try await model.draft($0) }, show: { _ in }, heat: { .serious })
        let processor = DictationProcessor(drafts: drafts) { await model.transcribe($0) }
        processor.append(speech(seconds: 6) + pause + speech(seconds: 1))
        await model.untilDraft(2)
        processor.append(speech(seconds: 1))
        try await Task.sleep(for: .milliseconds(200))
        #expect(await model.runs.count(where: \.isDraft) == 2, "the open piece has to wait for its next look")
        processor.cancel()
    }

    // MARK: When drafts run

    /// Catches drafts that start while the model loads, and ones that never come back after that.
    @Test func draftsWaitUntilTheyAreAllowed() async throws {
        let model = Model()
        let permissions = Permissions { $0 < 3 ? .later : .now(isInFront: false) }
        let processor = processor(model, permissions)
        processor.append(speech(seconds: 1))
        await model.untilDraft(1)
        #expect(await permissions.asked == 3)
        // The next draft starts only after the first one is noted.
        processor.append(speech(seconds: 1))
        await model.untilDraft(2)
        _ = try await processor.finish(formatter: formatter)
        let first = try #require(processor.draftSummary?.drafts.first)
        #expect(first.isInFront == false)
        #expect(first.audio == .seconds(1))
        #expect(first.took > .zero)
    }

    /// Catches a final text that waits until a draft is allowed.
    @Test func aDraftThatIsNeverAllowedHoldsNothingUp() async throws {
        let model = Model()
        let permissions = Permissions { _ in .later }
        let processor = processor(model, permissions)
        processor.append(speech(seconds: 1))
        await permissions.untilAsked(1)
        _ = try await processor.finish(formatter: formatter)
        #expect(await model.runs == [.chunk(.seconds(1))])
    }

    /// Catches "Thank you for watching." while nobody speaks.
    @Test func quietAudioIsNotDrafted() async throws {
        let model = Model()
        let permissions = Permissions { _ in .now(isInFront: true) }
        let processor = processor(model, permissions)
        processor.append(pause)
        await permissions.untilAsked(1)
        processor.append(speech(seconds: 1))
        await model.untilDraft(1)
        #expect(await model.runs == [.draft(.seconds(2))], "none for the pause alone")
        processor.cancel()
    }

    // MARK: After the dictation

    /// Catches a draft that goes on after X, and a model that is called free while it still ends its step.
    @Test func cancellingEndsTheDraft() async throws {
        let hasEnded = Mutex(false)
        let model = Model { _ in
            do {
                try await Task.sleep(for: Self.veryLong)
            } catch {
                await Self.oneMoreStep()
                hasEnded.withLock { $0 = true }
            }
        }
        let processor = processor(model)
        processor.append(speech(seconds: 1))
        await model.untilDraft(1)
        processor.cancel()
        await processor.modelIsFree.value
        #expect(hasEnded.withLock { $0 })
        #expect(await model.runs == [.draft(.seconds(1))])
    }

    /// Catches a dictation that uses the model while a cancelled one still does, also when a third one that never
    /// used it lies between them. Without drafts, as with the switch off, only the final text is there to wait.
    @Test(arguments: [true, false]) func theNextDictationWaitsForTheModel(withDrafts: Bool) async throws {
        let (untilLetGo, letGo) = AsyncStream.makeStream(of: Void.self)
        let model = Model { number in
            guard number == 1 else { return }
            do {
                try await Task.sleep(for: Self.veryLong)
            } catch {
                // The cancelled draft stays in the model until the test lets it go. A cancelled task cannot wait for
                // a stream, so another one does.
                await Task { for await _ in untilLetGo {} }.value
            }
        }
        let first = processor(model)
        first.append(speech(seconds: 1))
        await model.untilDraft(1)
        first.cancel()
        let second = processor(model, previous: first.modelIsFree, withDrafts: withDrafts)
        second.cancel()
        let third = processor(model, previous: second.modelIsFree, withDrafts: withDrafts)
        third.append(speech(seconds: 16) + pause + speech(seconds: 1))
        // The first chunk of the third is cut by now. One that does not wait reaches the model in this time.
        await Self.oneMoreStep()
        letGo.finish()
        #expect(try await third.finish(formatter: formatter).text.hasPrefix("Words"))
        #expect(await model.mostAtOnce == 1)
    }

    /// Catches audio and text of every dictation staying in memory, because each one points to the one before
    /// or because the task that shows the words never ends.
    @Test(arguments: [true, false]) func nothingOfADictationOutlivesIt(withDrafts: Bool) async throws {
        final class Token: Sendable {
            let isGone: AsyncStream<Never>.Continuation
            init(isGone: AsyncStream<Never>.Continuation) { self.isGone = isGone }
            deinit { isGone.finish() }
        }
        let (untilGone, isGone) = AsyncStream.makeStream(of: Never.self)
        // The next dictation holds it.
        let modelIsFree: Task<Void, Never>
        do {
            let held = Token(isGone: isGone)
            let model = Model()
            let panel = Panel()
            let drafts = Drafts(
                pace: Self.fast, health: patient, permission: { .now(isInFront: true) },
                transcribe: { try await model.draft($0) },
                show: {
                    _ = held
                    await panel.show($0)
                })
            let processor = DictationProcessor(drafts: withDrafts ? drafts : nil) { _ in
                _ = held
                return Transcript(text: "Done.")
            }
            processor.append(speech(seconds: 1))
            if withDrafts { await panel.until { !$0.isEmpty } }
            _ = try await processor.finish(formatter: formatter)
            modelIsFree = processor.modelIsFree
        }
        // The task that shows the words ends a moment after `finish`. If something stays, the watchdog ends the run.
        for await _ in untilGone {}
        await modelIsFree.value
    }
}

/// The steps of a dictation one by one, without a model and without a clock.
@Suite struct DictationAudioTests {
    private struct EngineBroke: Error {}

    private func recorded(_ samples: [Float]) -> DictationAudio {
        var audio = DictationAudio(limits: .init(), hasDrafts: true)
        _ = audio.append(samples)
        return audio
    }

    private func isOpen(_ audio: DictationAudio) -> Bool {
        var copy = audio
        return copy.startDraft() != .closed
    }

    /// Catches a draft between two chunks that both wait.
    @Test func noDraftStartsWhileAChunkWaits() {
        var audio = recorded(speech(seconds: 16) + pause)
        #expect(!isOpen(audio))
        #expect(audio.append(speech(seconds: 16) + pause).count == 1)
        audio.chunkIsDone("")
        #expect(!isOpen(audio), "one more waits")
        audio.chunkIsDone("")
        #expect(isOpen(audio))
    }

    /// Catches a draft after the last chunk, and one after X.
    @Test func noDraftStartsAfterTheTickOrX() {
        var finished = recorded(speech(seconds: 1))
        #expect(isOpen(finished))
        #expect(finished.finish() != nil)
        #expect(!isOpen(finished))
        finished.chunkIsDone("")
        #expect(!isOpen(finished))

        var cancelled = recorded(speech(seconds: 1))
        cancelled.cancel()
        #expect(!isOpen(cancelled))
    }

    /// Catches a failed draft that is repeated at once with the same audio, and a cancelled one whose words come late
    /// because its audio counts as seen.
    @Test func onlyACancelledDraftLeavesItsAudioNew() {
        var audio = recorded(speech(seconds: 2))
        #expect(audio.newAudio == .seconds(2))
        _ = audio.startDraft()
        #expect(audio.isDrafting)
        audio.draftWasCancelled()
        #expect(!audio.isDrafting)
        #expect(audio.newAudio == .seconds(2))
        _ = audio.startDraft()
        _ = audio.append(speech(seconds: 1))
        audio.draftFailed(EngineBroke())
        #expect(audio.newAudio == .seconds(1))
    }

    /// Catches numbers that mean something else than the page says. Each second here is a second of real time.
    @Test func theDelayIsThatOfTheOldestNewWord() {
        var audio = recorded(speech(seconds: 2))
        /// - Parameter time: what is spoken during the draft.
        func draft(for time: Int) {
            _ = audio.startDraft()
            #expect(audio.append(speech(seconds: time)).isEmpty)
            audio.draftIsDone("", took: .seconds(time), isInFront: false)
        }
        draft(for: 1)
        _ = audio.append(speech(seconds: 1))
        draft(for: 2)
        // Second 14 to 17.3 bring the cut, in the middle of the pause. The chunk takes 3 seconds.
        _ = audio.append(speech(seconds: 10) + pause)
        _ = audio.append(speech(seconds: 3))
        audio.chunkIsDone("")
        draft(for: 1)
        _ = audio.append(speech(seconds: 1))
        draft(for: 1)
        #expect(
            audio.summary.drafts == [
                // The first words were spoken at 0 and are there at 3.
                .init(
                    audio: .seconds(2), took: .seconds(1), isInFront: false, behind: .seconds(3),
                    followsChunk: false),
                // The first draft reached 2, and this one is there at 6.
                .init(
                    audio: .seconds(4), took: .seconds(2), isInFront: false, behind: .seconds(4),
                    followsChunk: false),
                // The second reached 4, and this one is there at 21. It has the audio after the cut at 16.3.
                .init(
                    audio: .milliseconds(3_700), took: .seconds(1), isInFront: false, behind: .seconds(17),
                    followsChunk: true),
                .init(
                    audio: .milliseconds(5_700), took: .seconds(1), isInFront: false, behind: .seconds(3),
                    followsChunk: false),
            ])
    }

    // MARK: Pieces

    private func fluent(_ numbers: ClosedRange<Int>) -> [Float] { numbers.flatMap(CountedSpeech.second) }

    private func words(_ look: DictationAudio.Look) -> [Int]? {
        if case .speech(let audio, _) = look { CountedSpeech.words(in: audio) } else { nil }
    }

    /// Catches drafts that get slower the longer nobody pauses, and a piece whose last words are never drafted.
    @Test func noDraftIsLongerThanAPiece() {
        var audio = recorded(fluent(1...12))
        #expect(audio.wait(for: DraftPace()) == nil)
        #expect(words(audio.startDraft()) == Array(1...5), "at the quietest place of the last 5 seconds")
        audio.draftIsDone("1 to 5", took: .zero, isInFront: true)
        #expect(words(audio.startDraft()) == Array(6...12))
        audio.draftIsDone("6 to 12", took: .zero, isInFront: true)
        #expect(audio.takeLiveText() == "1 to 5 6 to 12")
    }

    /// Catches words around a cut of the final text that are in no draft, or in two.
    @Test func aPieceAcrossACutIsDraftedAgain() {
        // The last piece began at 20 seconds, and the chunk is cut at 23.
        var audio = recorded(fluent(1...27))
        #expect(audio.append(CountedSpeech.second(28)).map(\.end) == [.seconds(23)])
        audio.chunkIsDone("1 to 23")
        #expect(words(audio.startDraft()) == Array(24...28))
    }

    /// Catches a hole in the text after a hiccup, and a piece that fails again at once, which would end live words
    /// for good.
    @Test func aPieceThatFailedIsDraftedOnceMoreButNotAtOnce() {
        var audio = recorded(fluent(1...11))
        #expect(words(audio.startDraft()) == Array(1...5))
        audio.draftFailed(EngineBroke())
        #expect(audio.wait(for: DraftPace()) == .seconds(1))
        _ = audio.append(CountedSpeech.second(12))
        #expect(audio.wait(for: DraftPace()) == nil)
        #expect(words(audio.startDraft()) == Array(1...5))
        audio.draftIsDone("1 to 5", took: .zero, isInFront: true)
        #expect(audio.wait(for: DraftPace()) == nil)
        #expect(words(audio.startDraft()) == Array(6...12))
    }

    /// Catches a delay for a draft that showed nothing new. The words of the first draft reach 9 seconds, and the piece
    /// that is cut then ends at 5.
    @Test func aPieceThatEndsBeforeTheWordsOnScreenHasNoDelay() {
        var audio = recorded(fluent(1...9))
        _ = audio.startDraft()
        audio.draftIsDone("1 to 9", took: .zero, isInFront: true)
        _ = audio.append(CountedSpeech.second(10) + CountedSpeech.second(11))
        #expect(words(audio.startDraft()) == Array(1...5))
        audio.draftIsDone("1 to 5", took: .zero, isInFront: true)
        #expect(audio.takeLiveText() == "1 to 9", "nothing goes from the screen")
        _ = audio.startDraft()
        audio.draftIsDone("6 to 11", took: .zero, isInFront: true)
        #expect(audio.takeLiveText() == "1 to 5 6 to 11")
        #expect(audio.summary.drafts.map(\.behind) == [.seconds(9), nil, .seconds(2)])
    }

    /// Catches a draft that ends in the same moment as its audio is cut. Its piece is gone then, and another one may be
    /// in its place.
    @Test func aDraftThatEndsWhenAChunkIsCutChangesNothing() {
        var audio = recorded(fluent(1...27))
        #expect(words(audio.startDraft()) == Array(1...5))
        // So much audio that the new pieces have a complete one too.
        #expect(audio.append(fluent(28...35)).count == 1)
        audio.draftIsDone("1 to 5", took: .zero, isInFront: true)
        #expect(audio.takeLiveText() == nil)
        audio.chunkIsDone("1 to 23")
        #expect(words(audio.startDraft())?.first == 24)
    }

    // MARK: A whole dictation

    /// Plays a dictation in steps of a tenth of a second, the way `DictationProcessor` and `DraftRunner` do it.
    /// - Parameters:
    ///   - draftTime: how many steps the model needs for a draft, and `chunkTime` for a chunk.
    /// - Returns: each text and the step at which it came, and the step at which each chunk was done.
    private func play(
        _ samples: [Float], draftTime: Int, chunkTime: Int
    ) -> (texts: [(step: Int, text: String)], chunksDone: [Int]) {
        enum Work {
            case nothing, rest
            case draft(PCM16kMono)
            case chunk(PCM16kMono)
        }
        var audio = DictationAudio(limits: .init(), hasDrafts: true)
        var work = Work.nothing
        var left = 0
        var chunks: [PCM16kMono] = []
        var texts: [(step: Int, text: String)] = []
        var chunksDone: [Int] = []
        for step in 0..<samples.count / 1_600 {
            chunks += audio.append(Array(samples[step * 1_600..<(step + 1) * 1_600])).map(\.audio)
            left -= 1
            switch work {
            case .draft where !chunks.isEmpty:
                audio.draftWasCancelled()
                work = .nothing
            case .draft(let speech) where left <= 0:
                audio.draftIsDone(CountedSpeech.draft(of: speech), took: .zero, isInFront: true)
                (work, left) = (.rest, draftTime / 2)
            case .chunk(let speech) where left <= 0:
                audio.chunkIsDone(CountedSpeech.chunk(of: speech))
                chunksDone.append(step)
                work = .nothing
            case .rest where left <= 0 || !chunks.isEmpty: work = .nothing
            default: break
            }
            if case .nothing = work {
                if !chunks.isEmpty {
                    (work, left) = (.chunk(chunks.removeFirst()), chunkTime)
                } else if audio.wait(for: DraftPace()) == nil,
                    case .speech(let speech, _) = audio.startDraft()
                {
                    (work, left) = (.draft(speech), draftTime)
                }
            }
            if let text = audio.takeLiveText() { texts.append((step, text)) }
        }
        return (texts, chunksDone)
    }

    /// Catches words that vanish, stand there twice or are missing in the middle, at the cuts and between them, and
    /// drafts that stay although the finished text is there. The model is fast, as on the owner's iPhone, and slow.
    @Test(arguments: [(1, 1), (4, 15), (9, 27), (14, 45), (25, 60)])
    func theTextOnlyGrowsWhateverTheModelTakes(draftTime: Int, chunkTime: Int) {
        // The pause is long enough for a piece and too early for a chunk.
        let samples = fluent(1...7) + pause + fluent(8...75) + pause + pause + fluent(76...90)
        let (texts, chunksDone) = play(samples, draftTime: draftTime, chunkTime: chunkTime)
        #expect(chunksDone.count >= 3)
        var last = 0
        var finished = 0
        for (step, text) in texts {
            let numbers = CountedSpeech.numbers(in: text)
            #expect(numbers == Array(1...max(1, numbers.count)), "at step \(step)")
            #expect(numbers.count >= last, "at step \(step)")
            last = numbers.count
            let words = text.split(separator: " ")
            let first = words.firstIndex { $0.hasSuffix("?") } ?? words.count
            #expect(words[first...].allSatisfy { $0.hasSuffix("?") }, "finished text comes first")
            #expect(first >= finished, "at step \(step)")
            finished = first
        }
        #expect(finished > 60, "the finished text replaced its drafts")
        #expect(last >= 90 - 10, "the words are not far behind at the end")
    }

    /// Catches a finished text that waits for the next words although nobody speaks.
    @Test(arguments: [1, 27]) func atAPauseTheFinishedTextAppearsWithinASecond(chunkTime: Int) throws {
        let samples = fluent(1...16) + (0..<8).flatMap { _ in pause }
        let (texts, chunksDone) = play(samples, draftTime: 9, chunkTime: chunkTime)
        let last = try #require(texts.last)
        #expect(last.text == (1...16).map(String.init).joined(separator: " "))
        #expect(last.step <= (try #require(chunksDone.first)) + 10)
    }

    /// Catches a draft of a microphone that delivers nothing.
    @Test func aSilentStartIsNotDrafted() {
        var audio = recorded(pause)
        #expect(audio.startDraft() == .quiet)
    }

    /// Catches a delay that counts the minutes in which nobody spoke, and a draft of a pause after a cut.
    @Test func silenceIsNotADelay() {
        var audio = recorded(speech(seconds: 16) + pause)
        audio.chunkIsDone("")
        _ = audio.append(pause + pause + pause)
        #expect(audio.startDraft() == .quiet)
        #expect(!audio.isDrafting)
        #expect(audio.newAudio == .zero)
        _ = audio.append(speech(seconds: 1))
        _ = audio.startDraft()
        audio.draftIsDone("", took: .zero, isInFront: true)
        #expect(audio.summary.drafts.map(\.behind) == [.seconds(1)])
        #expect(audio.summary.drafts.map(\.followsChunk) == [false])
    }

    /// Catches a wait at the tick that is mixed up with one at a cut.
    @Test func theWaitAtTheTickIsKeptApart() {
        var audio = recorded(speech(seconds: 1))
        audio.modelIsFree(after: .milliseconds(90))
        audio.modelIsFree(after: .milliseconds(30))
        #expect(audio.summary.longestStop == .milliseconds(90))
        #expect(audio.summary.stopAtTick == nil)
        _ = audio.finish()
        audio.modelIsFree(after: .milliseconds(40))
        #expect(audio.summary.longestStop == .milliseconds(90))
        #expect(audio.summary.stopAtTick == .milliseconds(40))
    }
}

@Suite struct DraftPaceTests {
    /// Catches a wrong share of work, which nobody would see until the phone is hot.
    @Test func theModelRestsAShareOfTheDraft() {
        #expect(DraftPace().rest(after: .seconds(2), at: .nominal, isLast: false) == .seconds(1))
        #expect(
            DraftPace().rest(after: .milliseconds(100), at: .nominal, isLast: false) == .milliseconds(300))
    }

    /// Catches an iPhone that gets hotter and hotter because the model works as much as on a cool one.
    @Test func itRestsLongerOnAWarmPhone() {
        let states: [ProcessInfo.ThermalState] = [.nominal, .fair, .serious, .critical]
        let rests = { isLast in states.map { DraftPace().rest(after: .seconds(1), at: $0, isLast: isLast) } }
        #expect(rests(false) == [.milliseconds(500), .seconds(2), .seconds(2), .seconds(2)])
        #expect(rests(true) == Array(repeating: .milliseconds(500), count: 4))
    }

    /// Catches a loop that looks again and again until the microphone delivers the last few samples.
    @Test func itSleepsForTheMissingTime() {
        #expect(DraftPace().wait(forNewAudio: .milliseconds(200)) == .milliseconds(800))
        #expect(DraftPace().wait(forNewAudio: .milliseconds(999)) == .milliseconds(100))
        #expect(DraftPace().wait(forNewAudio: .seconds(1)) == nil)
    }
}
