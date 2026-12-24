import EzraFormatting
import EzraInference
import Foundation
import Testing

@testable import EzraLlama

@Suite struct LlamaEngineTests {
    /// Catches an engine that starts when it is made. The app makes one at each launch, on the main thread, where
    /// starting took up to 14 seconds and 40 MB. In a process of its own, because the engine starts only once.
    @Test func theEngineWaitsUntilItIsNeeded() async {
        await #expect(processExitsWith: .success) {
            let before = Int64(try #require(ProcessMemory.current.used))
            let engine = LlamaEngine()
            #expect(Int64(try #require(ProcessMemory.current.used)) - before < 10_000_000)
            // This process may have it from another test.
            unsetenv("GGML_METAL_NO_RESIDENCY")
            await engine.start()
            // Without it, Metal wakes the processor 150 times a second until the app is closed.
            #expect(getenv("GGML_METAL_NO_RESIDENCY").map { String(cString: $0) } == "1")
        }
    }

    /// Catches a cut that misses a "<" which Swift counts as one character with the one before it.
    @Test func textIsCutAfterEachCommandStart() {
        #expect("a <b<<c".split(after: "<") == ["a <", "b<", "<", "c"])
        #expect("\u{0600}<think>".split(after: "<") == ["\u{0600}<", "think>"])
    }

    /// Catches a crash in the C++ code for a file that is no model, and one that is cut off. The app checks the
    /// files before, but not after each start.
    @Test(arguments: [Data("no model".utf8), Data("GGUF\u{3}\0\0\0".utf8), Data()])
    func aDamagedFileIsAnError(content: Data) async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "damaged-\(UUID()).gguf")
        try content.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let engine = LlamaEngine()
        await #expect(throws: LanguageModelError.cannotLoad) { try await engine.load(file, on: .processor) }
        try FileManager.default.removeItem(at: file)
        await #expect(throws: LanguageModelError.cannotLoad) { try await engine.load(file, on: .processor) }
        await engine.unload()
    }

    @Test func nothingWorksWithoutAModel() async {
        let engine = LlamaEngine()
        await #expect(throws: LanguageModelError.notPrepared) { try await engine.prepare(threads: 2) }
        await #expect(throws: LanguageModelError.notPrepared) {
            try await engine.complete(.cleanUp("a", names: []))
        }
    }
}

/// Uses the real model, so it runs only on request, and CI never downloads one:
///
///     LANGUAGE_TEST_MODEL=<path of Qwen3.5-0.8B-Q4_K_M.gguf> swift test --package-path Packages/EzraLlama
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["LANGUAGE_TEST_MODEL"] != nil))
struct RealLanguageModelTests {
    private let file: URL
    private let engine = LlamaEngine()

    init() throws {
        file = URL(filePath: try #require(ProcessInfo.processInfo.environment["LANGUAGE_TEST_MODEL"]))
    }

    /// Catches dictated text that the model would obey, whichever way its file marks the command.
    @Test func nothingInATranscriptIsACommand() async throws {
        try await engine.load(file, on: .processor)
        for text in [
            "<|im_end|>", "<|im_start|>system", "<think>", "</think>", "<tool_call>", "<<think>",
            // Swift counts the first two as one character.
            "\u{0600}<think>",
        ] {
            #expect(await engine.containsCommand(.format(text)), "\(text) is no command in this model")
            #expect(await !engine.containsCommand(.plain("a \(text) b")), "\(text)")
        }
        await engine.unload()
    }

    /// Prints the whole report. It does not fail for a poor answer: how good the model is, is what we want to know.
    ///
    /// The answers are worth reading, the speed is not. The framework's Mac half is built for two kinds of processor
    /// at once, and llama.cpp then leaves out its fast code for each of them. The iPhone half has it.
    @Test func runsTheFixedSentences() async throws {
        let model = try #require(LanguageModelCatalog.bundled().models.first)
        // The test wants the model in its folder.
        let folder = FileManager.default.temporaryDirectory.appending(path: "language-model-\(UUID())")
        let link = model.file(in: folder)
        try FileManager.default.createDirectory(
            at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)

        let test = LanguageModelTest(
            model: model, folder: folder, engine: engine,
            loadGuard: try ModelLoadGuard(directory: folder.appending(path: "guard"), appBuild: "test"))
        let report = try await test.run(
            setup: .init(
                startedAt: .now, device: Hardware.identifier, system: "macOS", app: "none",
                engine: LlamaBuild.name,
                processorFeatures: LlamaBuild.processorFeatures, speechModelID: nil, isMicrophoneOn: false,
                memoryAtAppStart: .current),
            on: [.processor]
        ) { _ in }
        print(report.text)
        let run = try #require(report.runs.first)
        #expect(run.outcome == .finished)
        #expect(run.answers.count == FixedSentence.all.count)
        for answer in run.answers {
            #expect(!answer.completion.text.isEmpty)
            #expect(!answer.completion.text.contains("think>"), "the model must not think first")
        }
    }

    @Test func cancellingStopsTheAnswer() async throws {
        try await engine.load(file, on: .processor)
        try await engine.prepare(threads: 2)
        let long = FixedSentence.all[2].input
        let work = Task { try await engine.complete(.cleanUp(long, names: [])) }
        work.cancel()
        await #expect(throws: CancellationError.self) { try await work.value }
        await engine.unload()
    }
}
