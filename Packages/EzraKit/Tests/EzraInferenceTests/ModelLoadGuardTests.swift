import EzraAudio
import Foundation
import Testing

@testable import EzraInference

@Suite struct ModelLoadGuardTests {
    private struct EngineBroke: Error {}

    /// Looks at the marker while it loads, and can leave it behind like a process that iOS ended.
    private actor LoadingEngine: SpeechEngine {
        let marker: URL
        let failure: (any Error)?
        private(set) var loads = 0
        private(set) var sawMarker = false

        init(marker: URL, failure: (any Error)? = nil) {
            self.marker = marker
            self.failure = failure
        }

        func prepare(_ model: InstalledModel) throws {
            loads += 1
            sawMarker = FileManager.default.fileExists(atPath: marker.path)
            if let failure { throw failure }
        }
        func transcribe(_ audio: PCM16kMono, options: TranscriptionOptions) -> Transcript {
            Transcript(text: "")
        }
        func unload() {}
    }

    private let folder: TemporaryFolder
    private let model = TestModel.installed()

    init() throws {
        folder = try TemporaryFolder()
    }

    private func makeGuard(
        available: Int64? = nil, iOS: String = "27.0", installation: String = "/first/Some.app"
    ) throws -> ModelLoadGuard {
        try ModelLoadGuard(
            directory: folder.url, appBuild: "1", osVersion: iOS, installation: installation,
            availableMemory: { available })
    }

    /// What is on disk when iOS ends the app during a load: the marker, copied while it is there.
    /// - Parameter leavesFirst: the app is off screen already when the load starts.
    private func crashDuringLoad(
        leavesFirst: Bool = false, after events: (@Sendable (ModelLoadGuard) -> Void)? = nil
    ) async throws {
        struct Crash: Error {}
        actor CrashingEngine: SpeechEngine {
            let marker: URL
            let copy: URL
            let events: @Sendable () -> Void
            init(marker: URL, copy: URL, events: @escaping @Sendable () -> Void) {
                (self.marker, self.copy, self.events) = (marker, copy, events)
            }
            func prepare(_ model: InstalledModel) throws {
                events()
                try? FileManager.default.copyItem(at: marker, to: copy)
                throw Crash()
            }
            func transcribe(_ audio: PCM16kMono, options: TranscriptionOptions) -> Transcript {
                .init(text: "")
            }
            func unload() {}
        }
        let loadGuard = try makeGuard()
        if leavesFirst { loadGuard.pause() }
        let copy = folder.url.appending(path: "copy")
        let engine = CrashingEngine(marker: loadGuard.markerFile, copy: copy) { events?(loadGuard) }
        await #expect(throws: Crash.self) { try await loadGuard.load(model, with: engine) }
        try? FileManager.default.moveItem(at: copy, to: loadGuard.markerFile)
    }

    @Test func theMarkerExistsOnlyDuringTheLoad() async throws {
        let loadGuard = try makeGuard()
        let engine = LoadingEngine(marker: loadGuard.markerFile)
        try await loadGuard.load(model, with: engine)
        #expect(await engine.sawMarker)
        #expect(!FileManager.default.fileExists(atPath: loadGuard.markerFile.path))
        try loadGuard.recoverAtLaunch()
        #expect(loadGuard.interruptedModelIDs().isEmpty)
    }

    // Bug: the user turns on Full Access while the first model is prepared, iOS ends the app, and the app then
    // refuses to load the model.
    @Test func anEndInTheBackgroundIsNotBlamedOnTheModel() async throws {
        try await crashDuringLoad { $0.pause() }
        let next = try makeGuard()
        try next.recoverAtLaunch()
        #expect(next.interruptedModelIDs().isEmpty)
    }

    // Bug: after a look at another app, a model that is too big closes the app at every launch.
    @Test func anEndAfterTheReturnStillCounts() async throws {
        try await crashDuringLoad {
            $0.pause()
            $0.resume()
        }
        let next = try makeGuard()
        try next.recoverAtLaunch()
        #expect(next.interruptedModelIDs() == ["test"])
    }

    // Bug: the same, but the download ends while the user is in Settings, so the load starts off screen.
    @Test func anEndOfALoadThatStartedInTheBackgroundIsNotBlamedOnTheModel() async throws {
        try await crashDuringLoad(leavesFirst: true)
        let next = try makeGuard()
        try next.recoverAtLaunch()
        #expect(next.interruptedModelIDs().isEmpty)
    }

    // Bug: a model that is too big closes the app at every launch, because its load once started off screen.
    @Test func aLoadFromTheBackgroundCountsAfterTheReturn() async throws {
        try await crashDuringLoad(leavesFirst: true) { $0.resume() }
        let next = try makeGuard()
        try next.recoverAtLaunch()
        #expect(next.interruptedModelIDs() == ["test"])
    }

    /// A model whose files are really there.
    private func installModel() async throws -> InstalledModel {
        let root = folder.url.appending(path: "models")
        let storage = try ModelStorage(root: root)
        let model = try TestModel.model()
        try await ModelInstaller(storage: storage, transport: FakeTransport(root: root)).install(model)
        return try #require(storage.installedModel(model))
    }

    @Test func anIOSUpdateMeansALongPreparationOnce() async throws {
        let model = try await installModel()
        let before = try makeGuard()
        #expect(before.needsLongPreparation(modelID: "test"), "a new model")
        #expect(!before.isFirstLoadAfterUpdate(modelID: "test"))
        try await before.load(model, with: LoadingEngine(marker: before.markerFile))
        #expect(try !makeGuard().needsLongPreparation(modelID: "test"), "a restart changes nothing")

        let after = try makeGuard(iOS: "27.1")
        #expect(after.needsLongPreparation(modelID: "test"))
        #expect(after.isFirstLoadAfterUpdate(modelID: "test"))
        try await after.load(model, with: LoadingEngine(marker: after.markerFile))
        #expect(!after.needsLongPreparation(modelID: "test"))
        #expect(!after.isFirstLoadAfterUpdate(modelID: "test"))
        #expect(after.needsLongPreparation(modelID: "other"))
    }

    /// Measured on an iPhone: a minute for the first load of an updated app, and a second for the next ones.
    @Test func anUpdateOfTheAppMeansALongPreparationOnce() async throws {
        let model = try await installModel()
        let before = try makeGuard()
        try await before.load(model, with: LoadingEngine(marker: before.markerFile))

        let after = try makeGuard(installation: "/second/Some.app")
        #expect(after.needsLongPreparation(modelID: "test"))
        #expect(after.isFirstLoadAfterUpdate(modelID: "test"))
        try await after.load(model, with: LoadingEngine(marker: after.markerFile))
        #expect(!after.needsLongPreparation(modelID: "test"))
        #expect(!after.isFirstLoadAfterUpdate(modelID: "test"))
    }

    /// The version before this one did not write down where the app was.
    @Test func aModelPreparedByAnOlderVersionIsPreparedAgain() async throws {
        try Data(#"{"modelID":"test","osVersion":"27.0"}"#.utf8)
            .write(to: folder.url.appending(path: "prepared.json"))
        let after = try makeGuard()
        #expect(after.needsLongPreparation(modelID: "test"))
        #expect(after.isFirstLoadAfterUpdate(modelID: "test"))
    }

    @Test func anIOSUpdateChecksEveryFileOnce() async throws {
        let model = try await installModel()
        let engine = LoadingEngine(marker: try makeGuard().markerFile)
        try await makeGuard().load(model, with: engine)

        // The same size, so that only the hash can tell.
        let file = model.folder.appending(path: TestModel.weight)
        var bytes = try Data(contentsOf: file)
        bytes[bytes.count / 2] ^= 1
        try bytes.write(to: file)

        let after = try makeGuard(iOS: "27.1")
        await #expect(throws: ModelFileError.self) { try await after.load(model, with: engine) }
        #expect(await engine.loads == 1, "the damaged file never reached the engine")
        #expect(after.isFirstLoadAfterUpdate(modelID: "test"), "the check is still due")
        #expect(after.interruptedModelIDs().isEmpty)
    }

    @Test func anErrorIsNotACrash() async throws {
        let loadGuard = try makeGuard()
        let engine = LoadingEngine(marker: loadGuard.markerFile, failure: EngineBroke())
        await #expect(throws: EngineBroke.self) { try await loadGuard.load(model, with: engine) }
        try makeGuard().recoverAtLaunch()
        #expect(loadGuard.interruptedModelIDs().isEmpty)
    }

    @Test func aCrashingLoadIsNotRepeated() async throws {
        try await crashDuringLoad()

        // The next launch, and the one after it, in case the user ignored the message.
        for _ in 1...2 {
            let loadGuard = try makeGuard()
            try loadGuard.recoverAtLaunch()
            #expect(loadGuard.interruptedModelIDs() == ["test"])
            let engine = LoadingEngine(marker: loadGuard.markerFile)
            await #expect(throws: ModelLoadError.endedTheAppBefore(modelID: "test")) {
                try await loadGuard.load(model, with: engine)
            }
            #expect(await engine.loads == 0)
        }

        // The user may try again, because any other crash leaves the same marker.
        let loadGuard = try makeGuard()
        try loadGuard.allowRetry(modelID: "test")
        let engine = LoadingEngine(marker: loadGuard.markerFile)
        try await loadGuard.load(model, with: engine)
        #expect(await engine.loads == 1)
        try makeGuard().recoverAtLaunch()
        #expect(loadGuard.interruptedModelIDs().isEmpty)
    }

    @Test func aRetryThatCrashesIsFlaggedAgain() async throws {
        try await crashDuringLoad()
        try makeGuard().recoverAtLaunch()
        try makeGuard().allowRetry(modelID: "test")
        try await crashDuringLoad()
        let loadGuard = try makeGuard()
        try loadGuard.recoverAtLaunch()
        #expect(loadGuard.interruptedModelIDs() == ["test"])
    }

    /// Catches one folder for both kinds of model: a language model that ended the app would then block speech
    /// at the next launch.
    @Test func aLanguageModelThatEndedTheAppDoesNotBlockSpeech() async throws {
        #expect(Set(ModelLoadGuard.Folder.allCases.map(\.rawValue)).count == 2)
        #expect(
            ModelLoadGuard.Folder.speech.rawValue == "LoadGuard", "earlier builds keep their markers there")
        func makeGuard(_ kind: ModelLoadGuard.Folder) throws -> ModelLoadGuard {
            try ModelLoadGuard(directory: folder.url.appending(path: kind.rawValue), appBuild: "1")
        }
        let language = try makeGuard(.language)
        let copy = folder.url.appending(path: "copy")
        let marker = language.markerFile
        try await language.load(model.model, in: model.folder, needing: 1) {
            // iOS ends the app here: the marker stays on the disk.
            try FileManager.default.copyItem(at: marker, to: copy)
        }
        try FileManager.default.moveItem(at: copy, to: marker)

        for kind in ModelLoadGuard.Folder.allCases { try makeGuard(kind).recoverAtLaunch() }
        #expect(try makeGuard(.language).interruptedModelIDs() == ["test"])
        #expect(try makeGuard(.speech).interruptedModelIDs().isEmpty)
    }

    @Test func tooLittleMemoryStopsTheLoad() async throws {
        let needed = model.model.estimatedPeakMemory
        let short = try makeGuard(available: needed - 1)
        let engine = LoadingEngine(marker: short.markerFile)
        await #expect(throws: ModelLoadError.notEnoughMemory(needed: needed, available: needed - 1)) {
            try await short.load(model, with: engine)
        }
        #expect(await engine.loads == 0)
        #expect(!FileManager.default.fileExists(atPath: short.markerFile.path), "nothing crashed")
        try await makeGuard(available: needed).load(model, with: engine)
        #expect(await engine.loads == 1)
    }

    @Test func anUnreadableMarkerDoesNotBlockTheApp() throws {
        let loadGuard = try makeGuard()
        try Data("{".utf8).write(to: loadGuard.markerFile)
        try loadGuard.recoverAtLaunch()
        #expect(!FileManager.default.fileExists(atPath: loadGuard.markerFile.path))
        try loadGuard.recoverAtLaunch()
    }
}

@Suite struct LoadPlanTests {
    private let large = "large-v3-v20240930_626MB"
    private let catalog: ModelCatalog

    init() throws {
        catalog = try ModelCatalog.bundled()
    }

    private func plan(_ active: String?, installed: Set<String>, interrupted: Set<String> = []) -> LoadPlan {
        LoadPlan(activeID: active, installedIDs: installed, interruptedIDs: interrupted, catalog: catalog)
    }

    @Test func loadsAHealthyModel() {
        #expect(plan("small.en", installed: ["small.en"]) == .load(modelID: "small.en"))
        // Another model's crash does not matter.
        #expect(plan("small.en", installed: ["small.en"], interrupted: [large]) == .load(modelID: "small.en"))
    }

    @Test func asksWhenThereIsNothingToLoad() {
        #expect(plan(nil, installed: ["small.en"]) == .chooseModel)
        #expect(plan("small.en", installed: []) == .chooseModel)
        #expect(plan("removed-from-catalog", installed: ["removed-from-catalog"]) == .chooseModel)
    }

    @Test func fallsBackToTheLargestSafeInstalledModel() {
        let installed: Set = [large, "small.en", "base.en", "tiny.en"]
        #expect(
            plan(large, installed: installed, interrupted: [large]) == .fallBack(from: large, to: "small.en"))
        #expect(
            plan(large, installed: installed, interrupted: [large, "small.en"])
                == .fallBack(from: large, to: "base.en"))
        #expect(
            plan("small.en", installed: ["small.en", "tiny.en"], interrupted: ["small.en"])
                == .fallBack(from: "small.en", to: "tiny.en"))
    }

    @Test func suggestsADownloadWhenNothingSmallerIsInstalled() {
        #expect(
            plan("small.en", installed: ["small.en"], interrupted: ["small.en"])
                == .blocked(modelID: "small.en", suggestion: "base.en"))
        #expect(
            plan("small.en", installed: ["small.en"], interrupted: ["small.en", "base.en"])
                == .blocked(modelID: "small.en", suggestion: "tiny.en"))
        #expect(
            plan("tiny.en", installed: ["tiny.en"], interrupted: ["tiny.en"])
                == .blocked(modelID: "tiny.en", suggestion: nil))
    }
}
