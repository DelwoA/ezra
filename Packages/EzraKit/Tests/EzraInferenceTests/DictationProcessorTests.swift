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
        let recording = try await DictationRecorder(source: FixtureAudioSource(audio)).record()
        return try await DictationProcessor(engine: engine).process(recording.audio, formatter: formatter)
    }

    @Test func recordsTranscribesAndFormats() async throws {
        let raw = " Um, ask whisper kit to write a test. "
        let engine = FakeSpeechEngine(responses: [.text(raw), .text(raw)])
        await engine.prepare(TestModel.installed())
        let glossary = try Glossary(entries: [.init(spoken: "whisper kit", replacement: "WhisperKit")])

        let prompt = try await dictate(
            speech, engine: engine, formatter: TranscriptFormatter(options: .prompt, glossary: glossary))
        #expect(prompt.text == "Ask WhisperKit to write a test.")
        #expect(prompt.transcript.text == raw)
        #expect(prompt.audioDuration == .seconds(1))
        #expect(prompt.latency > .zero)

        let dictation = try await dictate(
            speech, engine: engine, formatter: TranscriptFormatter(options: .dictation))
        #expect(dictation.text == "Um, ask whisper kit to write a test.")
        #expect(await engine.receivedAudio == [speech, speech], "the engine gets every sample")
    }

    @Test(arguments: [
        "", "  \n", "[BLANK_AUDIO]", " [BLANK_AUDIO] [BLANK_AUDIO]", "(wind blowing)", "*sighs*", "Um.",
    ])
    func reportsWhenNothingWasSaid(raw: String) async throws {
        let engine = FakeSpeechEngine(responses: [.text(raw)])
        await engine.prepare(TestModel.installed())
        await #expect(throws: DictationError.noSpeech) {
            try await dictate(speech, engine: engine, formatter: TranscriptFormatter(options: .prompt))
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
            speech, engine: engine, formatter: TranscriptFormatter(options: .dictation))
        #expect(result.text == expected)
    }

    /// Whisper invents sentences for pure silence, so it must not see it.
    @Test(arguments: [0, 16_000]) func aDeadMicrophoneNeverReachesTheEngine(samples: Int) async throws {
        let engine = FakeSpeechEngine(responses: [.text("Thank you for watching.")])
        await engine.prepare(TestModel.installed())
        await #expect(throws: DictationError.noSpeech) {
            try await dictate(
                PCM16kMono(samples: Array(repeating: 0, count: samples)), engine: engine,
                formatter: TranscriptFormatter(options: .dictation))
        }
        #expect(await engine.receivedAudio.isEmpty)
    }

    @Test func passesOnEngineErrors() async throws {
        let engine = FakeSpeechEngine(responses: [.failure(EngineBroke())])
        await engine.prepare(TestModel.installed())
        await #expect(throws: EngineBroke.self) {
            try await dictate(speech, engine: engine, formatter: TranscriptFormatter(options: .dictation))
        }
    }
}
