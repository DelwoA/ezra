import EzraAudio
import EzraInference
import Foundation
import Testing

@testable import EzraWhisperKit

@Suite struct WhisperKitSpeechEngineTests {
    private let audio = PCM16kMono(samples: Array(repeating: 0.1, count: 16_000))

    @Test func needsAPreparedModel() async {
        await #expect(throws: SpeechEngineError.notPrepared) {
            try await WhisperKitSpeechEngine().transcribe(audio, options: .init())
        }
    }

    /// Without the check, WhisperKit would look for the tokenizer on the internet.
    @Test func refusesAModelWithoutItsTokenizer() async throws {
        let model = InstalledModel(
            model: try #require(ModelCatalog.bundled().models.first), folder: URL(filePath: "/nowhere"))
        await #expect(throws: ModelFileError.missing(path: "config.json")) {
            try await WhisperKitSpeechEngine().prepare(model)
        }
    }
}

/// Uses a real model, so it runs only on request:
///
///     WHISPER_TEST_MODEL=<folder with weights and tokenizer of tiny.en> WHISPER_TEST_AUDIO=<speech file> \
///     WHISPER_TEST_TEXT="<words that must appear>" swift test --package-path Packages/EzraWhisperKit
@Suite(.enabled(if: ProcessInfo.processInfo.environment["WHISPER_TEST_MODEL"] != nil))
struct RealModelTests {
    @Test func transcribesSpeech() async throws {
        let environment = ProcessInfo.processInfo.environment
        let folder = URL(filePath: try #require(environment["WHISPER_TEST_MODEL"]))
        let audio = try FixtureAudioSource.samples(
            contentsOf: URL(filePath: try #require(environment["WHISPER_TEST_AUDIO"])))
        let model = InstalledModel(
            model: try #require(ModelCatalog.bundled().model(id: "tiny.en")), folder: folder)

        let engine = WhisperKitSpeechEngine()
        try await engine.prepare(model)
        let transcript = try await engine.transcribe(audio, options: .init())
        #expect(
            transcript.text.lowercased().contains(try #require(environment["WHISPER_TEST_TEXT"]).lowercased())
        )
        #expect(!transcript.text.contains("<|"), "special tokens are not text")
        let last = try #require(transcript.segments.last)
        #expect(last.end > 0 && last.end <= audio.duration / .seconds(1) + 1)

        // A draft of the first seconds is shorter, and leaves nothing behind that changes the final text.
        let start = PCM16kMono(samples: Array(audio.samples.prefix(3 * PCM16kMono.sampleRate)))
        let draft = try await engine.transcribe(start, options: .init(isDraft: true))
        #expect(!draft.text.isEmpty && draft.text.count < transcript.text.count)
        #expect(!draft.text.contains("<|"))
        #expect(try await engine.transcribe(audio, options: .init()) == transcript)

        // Cancelling must stop the work, not only hide its result.
        let work = Task { try await engine.transcribe(audio, options: .init()) }
        work.cancel()
        await #expect(throws: (any Error).self) { try await work.value }

        await engine.unload()
        await #expect(throws: SpeechEngineError.notPrepared) {
            try await engine.transcribe(audio, options: .init())
        }
    }
}
