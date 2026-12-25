import EzraAudio
import EzraDictation
import Foundation
import Testing

@testable import EzraInference

@Suite struct KeyboardModelsTests {
    private let folder: TemporaryFolder
    private let root: URL
    private let models: KeyboardModels

    init() throws {
        folder = try TemporaryFolder()
        root = folder.url.appending(path: "shared/models")
        models = KeyboardModels(root: root)
    }

    /// As the app keeps it.
    private func install(_ id: String) throws -> InstalledModel {
        let place = folder.url.appending(path: "installed/\(id)")
        for (name, data) in TestModel.contents {
            let file = place.appending(path: name)
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file)
        }
        return InstalledModel(model: try TestModel.catalog(ids: [id]).models[0], folder: place)
    }

    private var names: [String] {
        get throws { try FileManager.default.contentsOfDirectory(atPath: root.path).sorted() }
    }

    @Test func theKeyboardGetsTheActiveModelAlone() async throws {
        let first = try install("first")
        let second = try install("second")
        #expect(!models.has(first.model))

        try await models.share(first)
        #expect(models.has(first.model))
        #expect(
            try Data(contentsOf: root.appending(path: "first/Encoder.mlmodelc/weights/weight.bin"))
                == TestModel.contents[TestModel.weight])

        try await models.share(second)
        #expect(models.has(second.model))
        #expect(try names == ["second"])
        // The app's own files are still there.
        #expect(FileManager.default.fileExists(atPath: first.folder.appending(path: TestModel.weight).path))
    }

    /// Catches a copy at every launch: the keyboard may have the files open, and Core ML would prepare them again.
    @Test func whatIsThereStays() async throws {
        let model = try install("test")
        try await models.share(model)
        let file = root.appending(path: "test/config.json").path
        let before = try FileManager.default.attributesOfItem(atPath: file)[.systemFileNumber] as? Int
        try await models.share(model)
        #expect(try FileManager.default.attributesOfItem(atPath: file)[.systemFileNumber] as? Int == before)
    }

    /// Catches a model that stays broken for the keyboard, and one that it would open while files are missing.
    @Test func aDamagedOrUnfinishedCopyIsMadeAgain() async throws {
        let model = try install("test")
        try await models.share(model)
        try Data("short".utf8).write(to: root.appending(path: "test/Encoder.mlmodelc/weights/weight.bin"))
        #expect(!models.has(model.model))
        // The app ended while it copied.
        try FileManager.default.createDirectory(
            at: root.appending(path: ".unfinished"), withIntermediateDirectories: true)

        try await models.share(model)
        #expect(models.has(model.model))
        #expect(try names == ["test"])
    }

    @Test func aModelForOtherLanguagesIsRefused() async throws {
        let bundled = try ModelCatalog.bundled()
        let other = try #require(bundled.models.first { $0.languages == .multilingual })
        await #expect(throws: KeyboardModels.CopyError.onlyEnglish) {
            try await models.share(InstalledModel(model: other, folder: folder.url))
        }
        #expect(bundled.english.models.allSatisfy { $0.languages == .english })
        #expect(!bundled.english.models.isEmpty)
    }

    // MARK: The app's engine

    private let audio = PCM16kMono(samples: [0, 0.5])

    /// Catches an app that loads the model for itself at every launch, which takes a minute after an update, and one that
    /// can no longer write what an earlier version has recorded.
    @Test func theAppLoadsTheModelOnlyWhenItHasToWrite() async throws {
        let inner = FakeSpeechEngine(responses: [.text("one"), .text("two")])
        let engine = KeyboardSpeechEngine(copies: models, engine: inner)
        let model = try install("test")
        await #expect(throws: SpeechEngineError.notPrepared) {
            try await engine.transcribe(audio, options: .init())
        }

        try await engine.prepare(model)
        #expect(models.has(model.model))
        await #expect(throws: SpeechEngineError.notPrepared) {
            try await inner.transcribe(audio, options: .init())
        }
        #expect(try await engine.transcribe(audio, options: .init()).text == "one")
        #expect(try await engine.transcribe(audio, options: .init()).text == "two")
    }

    /// Catches a deleted model that the keyboard goes on using, and the space that it takes then.
    @Test func aDeletedModelGoesFromTheKeyboardToo() async throws {
        let engine = KeyboardSpeechEngine(copies: models, engine: FakeSpeechEngine(responses: []))
        let model = try install("test")
        try await engine.prepare(model)
        await engine.unload()
        #expect(!models.has(model.model))
        #expect(try names.isEmpty)
        await #expect(throws: SpeechEngineError.notPrepared) {
            try await engine.transcribe(audio, options: .init())
        }
    }
}
