import EzraDictation
import Foundation
import Testing

@testable import EzraInference

@Suite(.timeLimit(.minutes(1))) struct RemovedLanguageModelTests {
    private let folder: TemporaryFolder
    private let storage: ModelStorage

    /// As build 6 named them. A phone has these names, so they must not follow a change in the code.
    private let left = [
        "Models/installed/qwen3.5-0.8b-q4_k_m/weights/Qwen3.5-0.8B-Q4_K_M.gguf",
        "Models/installed/qwen3.5-0.8b-q4_k_m/installed.json",
        "Models/staging/qwen3.5-0.8b-q4_k_m/weights/Qwen3.5-0.8B-Q4_K_M.gguf",
        "Models/staging/qwen3.5-0.8b-q4_k_m/resume/weights/Qwen3.5-0.8B-Q4_K_M.gguf",
        "LanguageModelLoadGuard/interrupted.json",
    ]

    init() throws {
        folder = try TemporaryFolder()
        storage = try ModelStorage(root: folder.url.appending(path: "Models"))
    }

    private func write(_ paths: [String]) throws {
        for path in paths {
            let file = folder.url.appending(path: path)
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("content".utf8).write(to: file)
        }
    }

    private func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: folder.url.appending(path: path).path)
    }

    private func launch(_ downloader: ModelDownloader? = nil) async -> Bool {
        await RemovedLanguageModel(
            storage: storage, support: folder.url,
            downloader: downloader ?? ModelDownloader(root: storage.root, configuration: .ephemeral)
        ).delete()
    }

    /// Catches half a gigabyte that stays on the phone, and a deletion that reaches a speech model, a recording or a
    /// folder with a similar name.
    @Test func deletesItsOwnFilesAndNothingElse() async throws {
        let others = [
            "Models/installed/small.en/weights/model.bin", "Models/staging/base.en/resume/weights/model.bin",
            "Models/installed/qwen3.5-0.8b-q4_k_m-other/file", "Models/installed/stranger/file",
            "LoadGuard/prepared.json", "PreparedModels/installation.txt", "Recordings/sound",
        ]
        try write(left + others)
        #expect(await launch())
        for name in ["Models/installed", "Models/staging"] {
            #expect(!exists("\(name)/qwen3.5-0.8b-q4_k_m"))
        }
        #expect(!exists("LanguageModelLoadGuard"))
        for other in others { #expect(exists(other), "\(other)") }

        #expect(await !launch(), "the second launch finds nothing")
        for other in others { #expect(exists(other), "\(other)") }
    }

    /// Catches a deletion that stops at the first folder that is not there: a crash in the middle, a download that was
    /// never finished, or a page that nobody opened.
    @Test(arguments: 0..<5) func deletesWhatIsThere(index: Int) async throws {
        try write([left[index]])
        #expect(await launch())
        #expect(!exists(left[index]))
        #expect(await !launch())
    }

    /// Catches a download of the model that goes on after the update, and the download of a speech model that is
    /// stopped with it.
    @Test func stopsOnlyItsOwnDownload() async throws {
        let server = try await LocalServer(files: [
            "old": Data(count: 400_000), "speech": Data(count: 400_000),
        ])
        server.behavior.withLock { $0.pauseAfter = 200_000 }
        let downloader = ModelDownloader(root: storage.root, configuration: .ephemeral, server: server.url)
        func start(_ remotePath: String, model: String) async -> Task<Void, any Error> {
            let arrived = AsyncStream<Void>.makeStream()
            let request = FileRequest(
                remotePath: remotePath, destination: "staging/\(model)/weights/file",
                resumeData: "staging/\(model)/resume/weights/file")
            let work = Task {
                try await downloader.download(request) { if $0 >= 200_000 { arrived.continuation.finish() } }
            }
            for await _ in arrived.stream {}
            return work
        }
        try write([left[2]])
        let old = await start("old", model: "qwen3.5-0.8b-q4_k_m")
        let speech = await start("speech", model: "small.en")

        #expect(await launch(downloader))
        await #expect(throws: CancellationError.self) { try await old.value }
        #expect(await downloader.hasRunningTasks(under: "staging/small.en/"))
        #expect(!exists("Models/staging/qwen3.5-0.8b-q4_k_m"), "nothing is written after the deletion")
        speech.cancel()
        _ = await speech.result
    }
}
