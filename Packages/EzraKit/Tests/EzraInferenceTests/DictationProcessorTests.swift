import EzraAudio
import EzraFormatting
import EzraInference
import Foundation
import Testing

/// Audio, engine and formatter together, as the app uses them.
@Suite(.timeLimit(.minutes(1))) struct DictationProcessorTests {
    private struct EngineBroke: Error {}

    private let speech = PCM16kMono(samples: (0..<16_000).map { 0.2 * sin(Float($0) / 10) })

    private func dictate(
        _ audio: PCM16kMono, engine: FakeSpeechEngine, formatter: TranscriptFormatter
    ) async throws -> Dictation {
        let processor = DictationProcessor { try await engine.transcribe($0, options: .init()) }
        _ = try await DictationRecorder(source: FixtureAudioSource(audio)).record {
            processor.append($0.samples)
        }
        return try await processor.finish(formatter: formatter)
    }

    @Test func recordsTranscribesAndFormats() async throws {
        let raw = " Um, ask whisper kit to write a test. "
        let engine = FakeSpeechEngine(responses: [.text(raw), .text(raw)])
        await engine.prepare(TestModel.installed())
        let glossary = try Glossary(entries: [.init(spoken: "whisper kit", replacement: "WhisperKit")])

        let clean = try await dictate(
            speech, engine: engine, formatter: TranscriptFormatter(removesFillers: true, glossary: glossary))
        #expect(clean.text == "Ask WhisperKit to write a test.")
        #expect(clean.transcript.text == "Um, ask whisper kit to write a test.")
        #expect(clean.audioDuration == .seconds(1))
        #expect(clean.latency > .zero)

        let verbatim = try await dictate(
            speech, engine: engine, formatter: TranscriptFormatter(removesFillers: false))
        #expect(verbatim.text == "Um, ask whisper kit to write a test.")
        #expect(await engine.receivedAudio == [speech, speech], "the engine gets every sample")
    }

    @Test(arguments: [
        "", "  \n", "[BLANK_AUDIO]", " [BLANK_AUDIO] [BLANK_AUDIO]", "(wind blowing)", "*sighs*", "Um.",
    ])
    func reportsWhenNothingWasSaid(raw: String) async throws {
        let engine = FakeSpeechEngine(responses: [.text(raw)])
        await engine.prepare(TestModel.installed())
        await #expect(throws: DictationError.noSpeech) {
            try await dictate(speech, engine: engine, formatter: TranscriptFormatter(removesFillers: true))
        }
    }

    @Test(arguments: [
        ("Call me (soon). [BLANK_AUDIO]", "Call me (soon)."),
        ("(See the appendix) for details.", "(See the appendix) for details."),
    ])
    func keepsBracketsThatBelongToSpeech(raw: String, expected: String) async throws {
        let engine = FakeSpeechEngine(responses: [.text(raw)])
        await engine.prepare(TestModel.installed())
        let result = try await dictate(
            speech, engine: engine, formatter: TranscriptFormatter(removesFillers: false))
        #expect(result.text == expected)
    }

    /// Whisper invents sentences for pure silence, so it must not see it.
    @Test(arguments: [0, 16_000]) func aDeadMicrophoneNeverReachesTheEngine(samples: Int) async throws {
        let engine = FakeSpeechEngine(responses: [.text("Thank you for watching.")])
        await engine.prepare(TestModel.installed())
        await #expect(throws: DictationError.noSpeech) {
            try await dictate(
                PCM16kMono(samples: Array(repeating: 0, count: samples)), engine: engine,
                formatter: TranscriptFormatter(removesFillers: false))
        }
        #expect(await engine.receivedAudio.isEmpty)
    }

    @Test func passesOnEngineErrors() async throws {
        let engine = FakeSpeechEngine(responses: [.failure(EngineBroke())])
        await engine.prepare(TestModel.installed())
        await #expect(throws: EngineBroke.self) {
            try await dictate(speech, engine: engine, formatter: TranscriptFormatter(removesFillers: false))
        }
    }

    // MARK: Chunks

    private let pause = [Float](repeating: 0.000_1, count: 16_000)
    private func speech(seconds: Int) -> [Float] {
        (0..<16_000 * seconds).map { 0.2 * sin(Float($0 % 16_000) / 10) }
    }

    /// Records which chunks arrived, and answers when the test allows it.
    private actor Transcriber {
        private(set) var received: [PCM16kMono] = []
        private var answers: [Transcript]
        private var waiting: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

        init(_ answers: [Transcript]) { self.answers = answers }

        func transcribe(_ audio: PCM16kMono) -> Transcript {
            received.append(audio)
            for waiter in waiting where waiter.count <= received.count { waiter.continuation.resume() }
            waiting.removeAll { $0.count <= received.count }
            return answers.removeFirst()
        }

        func untilReceived(_ count: Int) async {
            guard received.count < count else { return }
            await withCheckedContinuation { waiting.append((count, $0)) }
        }
    }

    @Test func transcribesWhileTheRecordingGoesOnAndJoinsTheParts() async throws {
        let transcriber = Transcriber([
            Transcript(text: " We ship on", segments: [.init(start: 1, end: 2, text: " We ship on")]),
            Transcript(text: " whisper kit today. ", segments: [.init(start: 0.5, end: 1, text: "x")]),
        ])
        let processor = DictationProcessor { await transcriber.transcribe($0) }
        processor.append(speech(seconds: 16) + pause)
        // Would wait forever if the first chunk were held back until the end.
        await transcriber.untilReceived(1)
        processor.append(speech(seconds: 3))
        let glossary = try Glossary(entries: [.init(spoken: "on whisper kit", replacement: "on WhisperKit")])
        let result = try await processor.finish(formatter: .init(removesFillers: true, glossary: glossary))
        #expect(result.text == "We ship on WhisperKit today.", "formatting sees across the seam")
        #expect(result.audioDuration == .seconds(20))
        #expect(result.transcript.segments.map(\.start) == [1, 16.8], "times count from the start")
        #expect(await transcriber.received.map(\.duration) == [.milliseconds(16_300), .milliseconds(3_700)])
    }

    // Bug: after a call, the last words are missing, or a part that was already transcribed comes twice.
    @Test func aCutLosesNoSampleAndDoublesNone() async throws {
        let transcriber = Transcriber([Transcript(text: " We ship on"), Transcript(text: " Friday, and")])
        // The microphone is cut off in the middle of a piece.
        let said = speech(seconds: 16) + pause + speech(seconds: 3).dropLast(700)
        let processor = DictationProcessor { await transcriber.transcribe($0) }
        let source = FixtureAudioSource(PCM16kMono(samples: said), failure: AudioError.interrupted)
        let recording = try await DictationRecorder(source: source).record { processor.append($0.samples) }
        #expect(recording.end == .cutOff)
        let dictation = try await processor.finish(formatter: .init(removesFillers: true))
        #expect(dictation.text == "We ship on Friday, and")
        let heard = await transcriber.received
        #expect(heard.count == 2)
        // Not compared directly, because a failure would print every sample.
        let isAllThere = heard.flatMap(\.samples) == said
        #expect(isAllThere)
    }

    @Test func aRestWithoutSpeechIsNotTranscribed() async throws {
        let transcriber = Transcriber([
            Transcript(text: "Done."), Transcript(text: "Thank you for watching."),
        ])
        let processor = DictationProcessor { await transcriber.transcribe($0) }
        processor.append(speech(seconds: 16) + pause + pause + pause)
        #expect(try await processor.finish(formatter: .init(removesFillers: true)).text == "Done.")
        #expect(await transcriber.received.count == 1)
    }

    @Test func aChunkWithOnlyNoiseAddsNothing() async throws {
        let transcriber = Transcriber([Transcript(text: "One."), Transcript(text: "(door closes)")])
        let processor = DictationProcessor { await transcriber.transcribe($0) }
        processor.append(speech(seconds: 16) + pause + speech(seconds: 1))
        #expect(try await processor.finish(formatter: .init(removesFillers: true)).text == "One.")
        #expect(await transcriber.received.count == 2)
    }

    /// Half a text would look finished, and nobody would notice what is missing.
    @Test func aFailedChunkFailsTheDictation() async throws {
        let engine = FakeSpeechEngine(
            responses: [.failure(EngineBroke()), .text("The end.")], isPrepared: true)
        let processor = DictationProcessor { try await engine.transcribe($0, options: .init()) }
        processor.append(speech(seconds: 16) + pause + speech(seconds: 3))
        await #expect(throws: EngineBroke.self) {
            try await processor.finish(formatter: .init(removesFillers: true))
        }
    }

    @Test func cancellingStopsARunningChunk() async throws {
        let engine = FakeSpeechEngine(responses: [.text("Late")], delay: .seconds(600), isPrepared: true)
        let processor = DictationProcessor { try await engine.transcribe($0, options: .init()) }
        processor.append(speech(seconds: 1))
        let work = Task { try await processor.finish(formatter: .init(removesFillers: true)) }
        while await engine.receivedAudio.isEmpty { await Task.yield() }
        work.cancel()
        await #expect(throws: CancellationError.self) { try await work.value }
    }
}
