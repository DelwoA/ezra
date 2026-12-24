import Foundation
import Synchronization
import Testing

@testable import EzraInference

@Suite(.timeLimit(.minutes(1))) struct ModelInstallerTests {
    private let folder: TemporaryFolder
    private let storage: ModelStorage
    private let transport: FakeTransport
    private let model: ModelCatalog.Model
    private var installer: ModelInstaller { ModelInstaller(storage: storage, transport: transport) }

    init() throws {
        folder = try TemporaryFolder()
        storage = try ModelStorage(root: folder.url)
        transport = FakeTransport(root: folder.url)
        model = try TestModel.model()
    }

    private var isInstalled: Bool {
        if case .installed = storage.state(of: model) { true } else { false }
    }

    @Test func installsAVerifiedModel() async throws {
        #expect(storage.state(of: model) == .notInstalled)
        let updates = Mutex<[InstallProgress]>([])
        try await installer.install(model) { update in updates.withLock { $0.append(update) } }
        #expect(isInstalled)
        let installed = try #require(storage.installedModel(model))
        try installed.preflight()
        let tokenizer = try Data(contentsOf: installed.tokenizerFolder.appending(path: "tokenizer.json"))
        #expect(tokenizer == TestModel.contents["tokenizer/tokenizer.json"])
        #expect(!FileManager.default.fileExists(atPath: storage.stagingFolder(model.id).path))
        updates.withLock {
            let bytes = $0.map(\.completedBytes)
            #expect(bytes.first == 0)
            #expect(bytes == bytes.sorted(), "progress never goes back")
            #expect($0.last?.isVerifying == true)
        }
        #expect(
            await transport.requests.map(\.remotePath).contains(
                "example/weights/resolve/\(model.weights.commit)/folder/Encoder.mlmodelc/weights/weight.bin"))
    }

    enum Damage: CaseIterable { case changed, cutOff, missing }

    /// The acceptance criterion of milestone M1, for the weights and for the tokenizer.
    @Test(arguments: Damage.allCases, ["tokenizer/tokenizer.json", TestModel.weight])
    func rejectsABadDownload(damage: Damage, name: String) async throws {
        let good = try #require(TestModel.contents[name])
        let path = String(name.drop { $0 != "/" }.dropFirst())
        let expected: any Error & Equatable
        switch damage {
        case .changed:
            var bad = good
            bad[bad.count / 2] ^= 1
            await transport.replace(name, with: bad)
            expected = ModelFileError.wrongHash(path: path)
        case .cutOff:
            await transport.replace(name, with: good.dropLast())
            expected = ModelFileError.wrongSize(
                path: path, expected: Int64(good.count), actual: Int64(good.count - 1))
        case .missing:
            await transport.replace(name, with: nil)
            expected = DownloadError.http(status: 404)
        }
        let error = await #expect(throws: (any Error).self) { try await installer.install(model) }
        #expect((error as? ModelFileError) == (expected as? ModelFileError))
        #expect((error as? DownloadError) == (expected as? DownloadError))
        #expect(!isInstalled)
        #expect(storage.installedModel(model) == nil)

        // The bad file must not survive to be trusted by the next attempt.
        await transport.replace(name, with: good)
        try await installer.install(model)
        #expect(isInstalled)
    }

    @Test func continuesWithoutFetchingGoodFilesAgain() async throws {
        await transport.replace(TestModel.weight, with: nil)
        await #expect(throws: DownloadError.http(status: 404)) { try await installer.install(model) }
        // The other files may have been cancelled with it, so put them there as an earlier run would.
        for (name, data) in TestModel.contents where name != TestModel.weight {
            let file = storage.stagingFolder(model.id).appending(path: name)
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file)
        }
        guard case .partial(let bytes) = storage.state(of: model) else {
            Issue.record("expected an unfinished download")
            return
        }
        #expect(bytes > 0)
        await transport.forgetRequests()
        await transport.replace(TestModel.weight, with: TestModel.contents[TestModel.weight])
        try await installer.install(model)
        #expect(await transport.requests.count == 1)
        #expect(isInstalled)
    }

    @Test(arguments: ["tokenizer/tokenizer.json", TestModel.weight])
    func repairFetchesOnlyTheBadFile(name: String) async throws {
        try await installer.install(model)
        let installed = try #require(storage.installedModel(model))
        // The same size, so that only the hash can tell.
        let file = installed.folder.appending(path: name)
        try Data(repeating: 0, count: TestModel.contents[name]!.count).write(to: file)
        await transport.forgetRequests()
        try await installer.install(model)
        #expect(await transport.requests.map(\.destination) == ["staging/test/\(name)"])
        #expect(try Data(contentsOf: file) == TestModel.contents[name])
    }

    @Test func noticesDamageAndNewVersions() async throws {
        try await installer.install(model)
        let installed = try #require(storage.installedModel(model))
        #expect(
            storage.state(of: try TestModel.model(commit: String(repeating: "b2", count: 20))) == .damaged)
        try FileManager.default.removeItem(at: installed.tokenizerFolder.appending(path: "tokenizer.json"))
        #expect(storage.state(of: model) == .damaged)
        #expect(storage.installedModel(model) == nil)
    }

    /// Catches a new receipt format that no longer reads what earlier builds wrote: everyone would have to
    /// download their speech model again after the update. And the other way round, for someone who goes back.
    @Test func aModelInstalledByAnEarlierBuildStaysInstalled() async throws {
        try await installer.install(model)
        let receipt = storage.installedFolder(model.id).appending(path: "installed.json")
        let written = try #require(
            JSONSerialization.jsonObject(with: Data(contentsOf: receipt)) as? [String: Any])
        #expect(Set(written.keys) == ["weightsCommit", "tokenizerCommit", "verifiedAt"])

        // As build 3 wrote it. The date counts from 2001.
        let commit = String(repeating: "a1", count: 20)
        try Data(
            #"{"tokenizerCommit":"\#(commit)","verifiedAt":788263200.5,"weightsCommit":"\#(commit)"}"#.utf8
        ).write(to: receipt)
        #expect(
            storage.state(of: model)
                == .installed(verifiedAt: Date(timeIntervalSinceReferenceDate: 788_263_200.5)))
        #expect(storage.installedModel(model) != nil)

        // Another commit, or a part that is missing, is still another version.
        for other in [
            #"{"tokenizerCommit":"\#(commit)","verifiedAt":1,"weightsCommit":"b2"}"#,
            #"{"verifiedAt":1,"weightsCommit":"\#(commit)"}"#,
        ] {
            try Data(other.utf8).write(to: receipt)
            #expect(storage.state(of: model) == .damaged)
        }
    }

    @Test func needsFreeSpace() async throws {
        let full = try ModelStorage(root: folder.url, freeSpace: { _ in 1_000 })
        let needed = model.downloadSize + ModelStorage.reserve
        await #expect(throws: ModelStorage.StorageError.notEnoughSpace(needed: needed, available: 1_000)) {
            try await ModelInstaller(storage: full, transport: transport).install(model)
        }
        #expect(await transport.requests.isEmpty)
        #expect(full.state(of: model) == .notInstalled, "nothing may look like a paused download")
        #expect(!FileManager.default.fileExists(atPath: full.stagingFolder(model.id).path))
        #expect(full.shortfall(for: model) == needed - 1_000)
    }

    @Test func aPausedDownloadNeedsOnlyTheRest() async throws {
        await transport.replace("tokenizer/tokenizer.json", with: nil)
        await #expect(throws: DownloadError.http(status: 404)) { try await installer.install(model) }
        guard case .partial(let saved) = storage.state(of: model) else {
            Issue.record("expected a paused download")
            return
        }
        #expect(saved > 0)
        await transport.replace(
            "tokenizer/tokenizer.json", with: TestModel.contents["tokenizer/tokenizer.json"])

        let rest = model.downloadSize - saved + ModelStorage.reserve
        let tooFull = try ModelStorage(root: folder.url, freeSpace: { _ in rest - 1 })
        #expect(tooFull.shortfall(for: model) == 1)
        await #expect(throws: ModelStorage.StorageError.self) {
            try await ModelInstaller(storage: tooFull, transport: transport).install(model)
        }
        #expect(tooFull.state(of: model) == .partial(bytes: saved), "the saved part stays")

        let enough = try ModelStorage(root: folder.url, freeSpace: { _ in rest })
        #expect(enough.shortfall(for: model) == nil)
        try await ModelInstaller(storage: enough, transport: transport).install(model)
        #expect(isInstalled)
    }

    @Test func recognizesAFullPhone() {
        let full = POSIXError(.ENOSPC)
        #expect(ModelStorage.isOutOfSpace(full))
        #expect(ModelStorage.isOutOfSpace(CocoaError(.fileWriteOutOfSpace)))
        #expect(
            ModelStorage.isOutOfSpace(URLError(.cannotWriteToFile, userInfo: [NSUnderlyingErrorKey: full])))
        #expect(!ModelStorage.isOutOfSpace(URLError(.notConnectedToInternet)))
        #expect(!ModelStorage.isOutOfSpace(POSIXError(.ENOENT)))
    }

    @Test func countsAndFreesItsSpace() async throws {
        #expect(storage.footprint() == 0)
        try await installer.install(model)
        #expect(storage.footprint() >= model.downloadSize)
        try storage.delete(model)
        #expect(storage.state(of: model) == .notInstalled)
        #expect(storage.footprint() == 0)
        try storage.delete(model)
    }

    @Test func staysOutOfBackups() throws {
        #expect(
            try folder.url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        #expect(try ModelStorage.systemFreeSpace(at: folder.url) > 0)
    }
}

/// The check before every load.
@Suite struct TokenizerPreflightTests {
    private let folder: TemporaryFolder
    private let installed: InstalledModel

    init() async throws {
        folder = try TemporaryFolder()
        let storage = try ModelStorage(root: folder.url)
        let model = try TestModel.model()
        try await ModelInstaller(storage: storage, transport: FakeTransport(root: folder.url)).install(model)
        installed = try #require(storage.installedModel(model))
        try installed.preflight()
    }

    @Test(arguments: ModelCatalog.requiredTokenizerFiles)
    func everyTokenizerFileMustBeThereAndUnchanged(name: String) throws {
        let file = installed.tokenizerFolder.appending(path: name)
        let size = try Data(contentsOf: file).count
        // The case that matters most: WhisperKit would answer an unreadable tokenizer with a download.
        try Data(repeating: 0, count: size).write(to: file)
        #expect(throws: ModelFileError.wrongHash(path: name)) { try installed.preflight() }
        try FileManager.default.removeItem(at: file)
        #expect(throws: ModelFileError.missing(path: name)) { try installed.preflight() }
        // A folder with the right name is not a file.
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        #expect(throws: ModelFileError.missing(path: name)) { try installed.preflight() }
    }

    @Test func theWeightsMustBeComplete() throws {
        let path = "Encoder.mlmodelc/weights/weight.bin"
        let file = installed.modelFolder.appending(path: path)
        let data = try Data(contentsOf: file)
        try data.dropLast(10).write(to: file)
        #expect(
            throws: ModelFileError.wrongSize(
                path: path, expected: Int64(data.count), actual: Int64(data.count - 10))
        ) { try installed.preflight() }
    }
}
