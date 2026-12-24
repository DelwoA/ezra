import Foundation
import Synchronization
import Testing

@testable import EzraInference

/// The real URLSession against a local server. Background sessions cannot run in a command line test, so
/// these use an ordinary one. The delegate code is the same.
@Suite(.timeLimit(.minutes(1))) struct ModelDownloaderTests {
    private let folder: TemporaryFolder
    private let server: LocalServer
    private let downloader: ModelDownloader
    private let model: ModelCatalog.Model
    private let weightPath: String

    init() async throws {
        folder = try TemporaryFolder()
        model = try TestModel.model()
        let commit = model.weights.commit
        server = try await LocalServer(
            files: Dictionary(
                uniqueKeysWithValues: TestModel.contents.map { name, data in
                    let parts = name.split(separator: "/", maxSplits: 1)
                    let folder = parts[0] == "weights" ? "folder/" : ""
                    return ("example/\(parts[0])/resolve/\(commit)/\(folder)\(parts[1])", data)
                }))
        weightPath = "example/weights/resolve/\(commit)/folder/Encoder.mlmodelc/weights/weight.bin"
        downloader = ModelDownloader(root: folder.url, configuration: .ephemeral, server: server.url)
    }

    private var weightRequest: FileRequest {
        FileRequest(remotePath: weightPath, destination: "out/weight.bin", resumeData: "resume/weight.bin")
    }
    private var weight: Data { TestModel.contents[TestModel.weight]! }
    private func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: folder.url.appending(path: path).path)
    }

    /// Starts a download, waits until part of the file has arrived, and cancels it.
    private func cancelHalfway() async throws {
        server.behavior.withLock { $0.pauseAfter = 200_000 }
        let arrived = AsyncStream<Void>.makeStream()
        let work = Task { [downloader, weightRequest] in
            try await downloader.download(weightRequest) {
                if $0 >= 200_000 { arrived.continuation.finish() }
            }
        }
        for await _ in arrived.stream {}
        #expect(await downloader.hasRunningTasks(under: "out/"))
        #expect(await !downloader.hasRunningTasks(under: "other/"))
        work.cancel()
        await #expect(throws: CancellationError.self) { try await work.value }
        server.behavior.withLock { $0.pauseAfter = nil }
        #expect(exists("resume/weight.bin"))
        #expect(!exists("out/weight.bin"))
    }

    @Test func installsAModelFromAServer() async throws {
        let storage = try ModelStorage(root: folder.url)
        try await ModelInstaller(storage: storage, transport: downloader).install(model)
        try #require(storage.installedModel(model)).preflight()
        #expect(server.requests.withLock { Set($0) }.count == TestModel.contents.count)
    }

    @Test func resumesWhereItStopped() async throws {
        try await cancelHalfway()
        try await downloader.download(weightRequest) { _ in }
        #expect(try Data(contentsOf: folder.url.appending(path: "out/weight.bin")) == weight)
        let last = try #require(server.requests.withLock { $0.last })
        let offset = try #require(
            last.split(separator: " ").last.flatMap { Int($0) }, "asked for the rest only")
        #expect(offset > 0)
        #expect(!exists("resume/weight.bin"))
    }

    @Test func startsAgainWhenResumingFails() async throws {
        try await cancelHalfway()
        server.behavior.withLock { $0.statusForRanges = 403 }
        try await downloader.download(weightRequest) { _ in }
        #expect(try Data(contentsOf: folder.url.appending(path: "out/weight.bin")) == weight)
        #expect(server.requests.withLock { $0.last } == weightPath)
    }

    @Test func startsAgainWithDamagedResumeData() async throws {
        try FileManager.default.createDirectory(
            at: folder.url.appending(path: "resume"), withIntermediateDirectories: true)
        try Data("not resume data".utf8).write(to: folder.url.appending(path: "resume/weight.bin"))
        try await downloader.download(weightRequest) { _ in }
        #expect(try Data(contentsOf: folder.url.appending(path: "out/weight.bin")) == weight)
    }

    /// The server's error page must not become a model file.
    @Test func anErrorPageIsNotAFile() async throws {
        let request = FileRequest(remotePath: "nothing/here", destination: "out/a", resumeData: "resume/a")
        await #expect(throws: DownloadError.http(status: 404)) {
            try await downloader.download(request) { _ in }
        }
        #expect(!exists("out/a"))
    }

    @Test func aBrokenConnectionIsAnError() async throws {
        server.behavior.withLock { $0.dropsConnections = true }
        await #expect(throws: URLError.self) { try await downloader.download(weightRequest) { _ in } }
        #expect(!exists("out/weight.bin"))
    }

    @Test func cancellingBeforeTheStartDoesNotHang() async throws {
        let work = Task { [downloader, weightRequest] in
            withUnsafeCurrentTask { $0?.cancel() }
            try await downloader.download(weightRequest) { _ in }
        }
        await #expect(throws: CancellationError.self) { try await work.value }
    }
}
