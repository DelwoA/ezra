import EzraAudio
import EzraFormatting
import Foundation
import Synchronization
import Testing

@testable import EzraInference

/// Different in every sample, so that lost, repeated or changed audio shows.
private func speech(seconds: Int) -> [Float] {
    (0..<16_000 * seconds).map { 0.3 * (0.5 + 0.5 * Float($0 % 15_991) / 15_991) }
}
private let pause = [Float](repeating: 0.000_1, count: 16_000)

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
        private var waiting:
            [(
                isDone: @Sendable ([ArraySlice<Float>]) -> Bool,
                continuation: CheckedContinuation<Void, Never>
            )] = []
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

        func draft(_ audio: PCM16kMono) async throws {
            begin(.draft(audio.duration))
            defer { running -= 1 }
            ends.append(audio.samples.suffix(100))
            for waiter in waiting where waiter.isDone(ends) { waiter.continuation.resume() }
            waiting.removeAll { $0.isDone(ends) }
            try await duringDraft(ends.count)
        }

        private func untilDrafts(_ isDone: @escaping @Sendable ([ArraySlice<Float>]) -> Bool) async {
            guard !isDone(ends) else { return }
            await withCheckedContinuation { waiting.append((isDone, $0)) }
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
        private var waiting: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []
        private let answer: @Sendable (Int) async -> Drafts.Permission

        /// - Parameter answer: gets the number of the question, counted from 1.
        init(_ answer: @escaping @Sendable (Int) async -> Drafts.Permission) { self.answer = answer }

        func ask() async -> Drafts.Permission {
            asked += 1
            for waiter in waiting where waiter.count <= asked { waiter.continuation.resume() }
            waiting.removeAll { $0.count <= asked }
            return await answer(asked)
        }

        func untilAsked(_ count: Int) async {
            guard asked < count else { return }
            await withCheckedContinuation { waiting.append((count, $0)) }
        }
    }

    /// Far longer than any of these tests takes, so that waiting for its end shows.
    private static let veryLong = Duration.seconds(20)

    /// A step of the model that has started goes on after a cancellation.
    private static func oneMoreStep() async {
        await Task { try? await Task.sleep(for: .milliseconds(50)) }.value
    }

    private static func fast(_ permissions: Permissions, _ model: Model) -> Drafts {
        var pace = DraftPace()
        pace.newAudio = .milliseconds(100)
        pace.shortestRest = .zero
        pace.restShare = 0
        pace.nextQuestion = .milliseconds(1)
        return Drafts(
            pace: pace, permission: { await permissions.ask() }, transcribe: { try await model.draft($0) })
    }

    private func processor(
        _ model: Model, _ permissions: Permissions = .init { _ in .now(isInFront: true) },
        previous: Task<Void, Never>? = nil, withDrafts: Bool = true
    ) -> DictationProcessor {
        DictationProcessor(previous: previous, drafts: withDrafts ? Self.fast(permissions, model) : nil) {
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
        let drafted = processor(model)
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

    /// Catches audio and text of every dictation staying in memory, because each one points to the one before.
    @Test func nothingOfADictationOutlivesIt() async throws {
        final class Token: Sendable {}
        weak var token: Token?
        var modelIsFree: Task<Void, Never>?
        do {
            let held = Token()
            token = held
            let processor = DictationProcessor { _ in
                _ = held
                return Transcript(text: "Done.")
            }
            processor.append(speech(seconds: 1))
            _ = try await processor.finish(formatter: formatter)
            modelIsFree = processor.modelIsFree
        }
        await modelIsFree?.value
        #expect(token == nil)
    }
}

/// The steps of a dictation one by one, without a model and without a clock.
@Suite struct DictationAudioTests {
    private struct EngineBroke: Error {}

    private func recorded(_ samples: [Float]) -> DictationAudio {
        var audio = DictationAudio(limits: .init())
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
        audio.chunkIsDone()
        #expect(!isOpen(audio), "one more waits")
        audio.chunkIsDone()
        #expect(isOpen(audio))
    }

    /// Catches a draft after the last chunk, and one after X.
    @Test func noDraftStartsAfterTheTickOrX() {
        var finished = recorded(speech(seconds: 1))
        #expect(isOpen(finished))
        #expect(finished.finish() != nil)
        #expect(!isOpen(finished))
        finished.chunkIsDone()
        #expect(!isOpen(finished))

        var cancelled = recorded(speech(seconds: 1))
        cancelled.cancel()
        #expect(!isOpen(cancelled))
    }

    /// Catches a model that refuses and is asked for five minutes, and drafts that end after one hiccup.
    @Test func twoFailuresInARowEndTheDrafts() {
        var audio = recorded(speech(seconds: 1))
        func fail() {
            _ = audio.startDraft()
            audio.draftFailed(EngineBroke())
        }
        fail()
        #expect(isOpen(audio))
        _ = audio.startDraft()
        audio.draftIsDone(audio: .seconds(1), took: .seconds(1), isInFront: true)
        fail()
        #expect(isOpen(audio), "the good one in between starts the count again")
        fail()
        #expect(!isOpen(audio))
        #expect(audio.summary.failures.count == 3)
        audio.chunkIsDone()
        #expect(!isOpen(audio), "also not after the next chunk")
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
            guard case .speech(let speechSoFar) = audio.startDraft() else { return }
            #expect(audio.append(speech(seconds: time)).isEmpty)
            audio.draftIsDone(audio: speechSoFar.duration, took: .seconds(time), isInFront: false)
        }
        draft(for: 1)
        _ = audio.append(speech(seconds: 1))
        draft(for: 2)
        // Second 14 to 17.3 bring the cut, in the middle of the pause. The chunk takes 3 seconds.
        _ = audio.append(speech(seconds: 10) + pause)
        _ = audio.append(speech(seconds: 3))
        audio.chunkIsDone()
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

    /// Catches a draft of a microphone that delivers nothing.
    @Test func aSilentStartIsNotDrafted() {
        var audio = recorded(pause)
        #expect(audio.startDraft() == .quiet)
    }

    /// Catches a delay that counts the minutes in which nobody spoke, and a draft of a pause after a cut.
    @Test func silenceIsNotADelay() {
        var audio = recorded(speech(seconds: 16) + pause)
        audio.chunkIsDone()
        _ = audio.append(pause + pause + pause)
        #expect(audio.startDraft() == .quiet)
        #expect(!audio.isDrafting)
        #expect(audio.newAudio == .zero)
        _ = audio.append(speech(seconds: 1))
        _ = audio.startDraft()
        audio.draftIsDone(audio: .seconds(4), took: .zero, isInFront: true)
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
        #expect(DraftPace().rest(after: .seconds(2)) == .seconds(1))
        #expect(DraftPace().rest(after: .milliseconds(100)) == .milliseconds(300))
    }

    /// Catches a loop that looks again and again until the microphone delivers the last few samples.
    @Test func itSleepsForTheMissingTime() {
        #expect(DraftPace().wait(forNewAudio: .milliseconds(200)) == .milliseconds(800))
        #expect(DraftPace().wait(forNewAudio: .milliseconds(999)) == .milliseconds(100))
        #expect(DraftPace().wait(forNewAudio: .seconds(1)) == nil)
    }
}
