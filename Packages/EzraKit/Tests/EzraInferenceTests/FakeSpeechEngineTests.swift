import EzraAudio
import EzraInference
import Foundation
import Testing

@Suite struct FakeSpeechEngineTests {
    private struct EngineBroke: Error {}

    private let model = InstalledModel(
        id: "test", modelFolder: URL(filePath: "/model"), tokenizerFolder: URL(filePath: "/tokenizer"))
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

@Suite struct PCM16kMonoTests {
    @Test func durationFollowsTheSampleRate() {
        #expect(PCM16kMono(samples: Array(repeating: 0, count: 24_000)).duration == .milliseconds(1_500))
        #expect(PCM16kMono(samples: []).duration == .zero)
    }
}
