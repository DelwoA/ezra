import EzraAudio
import EzraInference
import Foundation
import Testing

@Suite struct FakeSpeechEngineTests {
    private struct EngineBroke: Error {}

    private let model = TestModel.installed()
    private let audio = PCM16kMono(samples: [0, 0.5, -0.5])

    @Test func answersInOrderAndThenFallsSilent() async throws {
        let engine = FakeSpeechEngine(responses: [.text("one"), .failure(EngineBroke()), .text("two")])
        await engine.prepare(model)
        #expect(try await engine.transcribe(audio, options: .init()).text == "one")
        await #expect(throws: EngineBroke.self) { try await engine.transcribe(audio, options: .init()) }
        #expect(try await engine.transcribe(audio, options: .init()).text == "two")
        #expect(try await engine.transcribe(audio, options: .init()).text == "")
        #expect(await engine.receivedAudio == [audio, audio, audio, audio])
    }

    /// Catches a draft that takes the answer of the final text, so that a test or the demo passes for the wrong reason.
    @Test func draftsUseUpNoAnswer() async throws {
        let engine = FakeSpeechEngine(
            responses: [.text("one")],
            draft: { audio, earlier in
                guard earlier == 0 else { throw EngineBroke() }
                return "\(audio.samples.count) samples"
            }, isPrepared: true)
        #expect(try await engine.transcribe(audio, options: .init(isDraft: true)).text == "3 samples")
        await #expect(throws: EngineBroke.self) {
            try await engine.transcribe(audio, options: .init(isDraft: true))
        }
        #expect(try await engine.transcribe(audio, options: .init()).text == "one")
        #expect(await engine.receivedDrafts == [audio, audio])
        #expect(await engine.receivedAudio == [audio])
    }

    @Test func needsAPreparedModel() async throws {
        let engine: any SpeechEngine = FakeSpeechEngine(responses: [.text("one")])
        await #expect(throws: SpeechEngineError.notPrepared) {
            try await engine.transcribe(audio, options: .init())
        }
        try await engine.prepare(model)
        await engine.unload()
        await #expect(throws: SpeechEngineError.notPrepared) {
            try await engine.transcribe(audio, options: .init())
        }
    }

    @Test(.timeLimit(.minutes(1))) func stopsWhenCancelled() async throws {
        let engine = FakeSpeechEngine(responses: [.text("late")], delay: .seconds(3_600))
        await engine.prepare(model)
        let work = Task { try await engine.transcribe(audio, options: .init()) }
        work.cancel()
        await #expect(throws: CancellationError.self) { try await work.value }
    }
}
