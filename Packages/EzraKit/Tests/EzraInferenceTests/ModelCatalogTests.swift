import EzraInference
import Foundation
import Testing

@Suite struct ModelCatalogTests {
    private typealias Object = [String: Any]

    // Made-up values with the right shape.
    private static let commit = String(repeating: "a1", count: 20)
    private static let hash = String(repeating: "0f", count: 32)

    private func file(_ path: String, size: Int = 10, sha256: String = hash) -> Object {
        ["path": path, "size": size, "sha256": sha256]
    }

    private func source(_ files: [Object], commit: String = commit, folder: String = "") -> Object {
        ["repository": "example/repository", "commit": commit, "folder": folder, "files": files]
    }

    private var tokenizer: Object {
        source(ModelCatalog.requiredTokenizerFiles.map { file($0) })
    }

    private func model(
        _ id: String = "small", weights: Object? = nil, tokenizer: Object? = nil, fallback: String? = nil
    ) -> Object {
        [
            "id": id, "name": "Test", "size": "small", "languages": "english", "minimumMemory": 4,
            "fallback": fallback as Any,
            "weights": weights
                ?? source([file("Encoder.mlmodelc/weights/weight.bin", size: 100)], folder: "small"),
            "tokenizer": tokenizer ?? self.tokenizer,
        ]
    }

    private func decode(_ models: [Object]) throws -> ModelCatalog {
        try JSONDecoder().decode(
            ModelCatalog.self, from: JSONSerialization.data(withJSONObject: ["models": models]))
    }

    @Test func readsAValidManifest() throws {
        let catalog = try decode([model("small"), model("base")])
        #expect(catalog.models.map(\.id) == ["small", "base"])
        let small = try #require(catalog.models.first)
        #expect(small.languages == .english)
        #expect(small.weights.commit == Self.commit)
        #expect(small.weights.files.first?.sha256 == Self.hash)
        #expect(small.downloadSize == 130, "the tokenizer is part of the download")
    }

    @Test(arguments: ModelCatalog.requiredTokenizerFiles)
    func everyTokenizerFileIsRequired(name: String) {
        let incomplete = source(ModelCatalog.requiredTokenizerFiles.filter { $0 != name }.map { file($0) })
        #expect(throws: ModelCatalog.ValidationError.missingTokenizerFile(model: "small", path: name)) {
            try decode([model(tokenizer: incomplete)])
        }
    }

    @Test(arguments: ["main", "", String(repeating: "A1", count: 20)])
    func theSourceMustBeACommit(value: String) {
        #expect(throws: ModelCatalog.ValidationError.notACommit(model: "small", value: value)) {
            try decode([model(weights: source([file("a")], commit: value))])
        }
    }

    @Test(arguments: ["../a", "/a", "a/../../b", "a//b", "./a", ""])
    func pathsStayInsideTheModelFolder(path: String) {
        #expect(throws: ModelCatalog.ValidationError.unsafePath(model: "small", path: path)) {
            try decode([model(weights: source([file(path)]))])
        }
    }

    @Test func theSourceFolderMustBeSafeToo() {
        #expect(throws: ModelCatalog.ValidationError.unsafePath(model: "small", path: "../up")) {
            try decode([model(weights: source([file("a")], folder: "../up"))])
        }
    }

    @Test func everyFileNeedsAHashAndASize() {
        #expect(throws: ModelCatalog.ValidationError.invalidHash(model: "small", path: "a")) {
            try decode([model(weights: source([file("a", sha256: "abc")]))])
        }
        #expect(throws: ModelCatalog.ValidationError.invalidSize(model: "small", path: "a")) {
            try decode([model(weights: source([file("a", size: 0)]))])
        }
    }

    @Test func nothingMayBeListedTwiceOrLeftOut() {
        #expect(throws: ModelCatalog.ValidationError.duplicateModel(id: "small")) {
            try decode([model(), model()])
        }
        #expect(throws: ModelCatalog.ValidationError.duplicateFile(model: "small", path: "a")) {
            try decode([model(weights: source([file("a"), file("a")]))])
        }
        #expect(throws: ModelCatalog.ValidationError.noFiles(model: "small")) {
            try decode([model(weights: source([]))])
        }
    }

    @Test func aFallbackMustExistAndBeSmaller() throws {
        let big = source([file("a", size: 1_000)])
        let catalog = try decode([model("big", weights: big, fallback: "small"), model("small")])
        #expect(catalog.models.first.flatMap(catalog.fallback(for:))?.id == "small")
        typealias Invalid = ModelCatalog.ValidationError
        #expect(throws: Invalid.invalidFallback(model: "big", fallback: "gone")) {
            try decode([model("big", weights: big, fallback: "gone")])
        }
        // Two models of the same size could otherwise point at each other forever.
        #expect(throws: Invalid.invalidFallback(model: "a", fallback: "b")) {
            try decode([model("a", fallback: "b"), model("b", fallback: "a")])
        }
    }
}

/// Decoding the shipped manifest already checks commits, hashes, paths and tokenizer files.
@Suite struct BundledCatalogTests {
    private let catalog: ModelCatalog

    init() throws {
        catalog = try ModelCatalog.bundled()
    }

    @Test func holdsTheSupportedModels() {
        #expect(
            catalog.models.map(\.id)
                == ["tiny.en", "base.en", "small.en", "large-v3-v20240930_626MB", "small"])
    }

    /// WhisperKit cannot load a model without these, and WhisperKit's own folders lack the tokenizer.
    @Test func everyModelIsComplete() throws {
        for model in catalog.models {
            let weights = Set(model.weights.files.map(\.path))
            for part in ["MelSpectrogram", "AudioEncoder", "TextDecoder"] {
                #expect(weights.contains("\(part).mlmodelc/weights/weight.bin"), "\(model.id): \(part)")
                #expect(weights.contains("\(part).mlmodelc/model.mil"), "\(model.id): \(part)")
            }
            #expect(weights.contains("config.json"))
            #expect(weights.contains("generation_config.json"))
            #expect(model.weights.repository == "argmaxinc/whisperkit-coreml")
            // The weights and the tokenizer must belong to the same Whisper model.
            let family = model.id.hasPrefix("large-v3") ? "large-v3" : model.id
            #expect(model.tokenizer.repository == "openai/whisper-\(family)")
            #expect(model.weights.folder.hasPrefix("openai_whisper-\(model.id)"))
        }
    }

    @Test func sizesAreTheKnownOnes() {
        let megabytes = catalog.models.map { Int((Double($0.downloadSize) / 1_000_000).rounded()) }
        #expect(megabytes == [79, 149, 489, 629, 489])
    }

    /// The app rates speed and accuracy by this size, so a wrong one would mislead.
    @Test func aLargerSizeIsALargerDownload() {
        let bySize = Dictionary(grouping: catalog.models, by: \.size)
        let downloads = ModelCatalog.Model.Size.allCases.map { bySize[$0]?.map(\.downloadSize).max() ?? 0 }
        #expect(downloads == downloads.sorted())
        #expect(!downloads.contains(0), "every size is in use")
    }

    @Test func theModelForTheIPhone12RunsOnIt() throws {
        let model = try #require(catalog.model(id: Device.iPhone12.recommendedModelID))
        #expect(model.id == "small.en")
        #expect(Device.iPhone12.supports(model))
    }

    @Test func everyModelButTheSmallestHasAFallback() {
        for model in catalog.models { #expect((model.fallback == nil) == (model.id == "tiny.en")) }
    }
}

@Suite struct DeviceTests {
    private func device(_ identifier: String, gigabytes: Double) -> Device {
        Device(identifier: identifier, physicalMemory: UInt64(gigabytes * 1_073_741_824))
    }

    /// The memory is what these phones report, which is below the advertised size.
    @Test(arguments: [
        ("iPhone13,2", 3.6, "small.en", false),  // iPhone 12
        ("iPhone13,3", 5.5, "small.en", false),  // iPhone 12 Pro
        ("iPhone16,1", 7.4, "small.en", true),  // iPhone 15 Pro
        ("iPhone12,1", 3.7, "base.en", false),  // iPhone 11
        ("iPhone11,8", 2.8, "base.en", false),  // iPhone XR
        ("iPad13,4", 7.5, "base.en", true),
        ("unknown", 0, "base.en", false),
    ])
    func choosesByChipAndMemory(identifier: String, memory: Double, recommended: String, large: Bool) throws {
        let device = device(identifier, gigabytes: memory)
        let catalog = try ModelCatalog.bundled()
        #expect(device.recommendedModelID == recommended)
        #expect(device.supports(try #require(catalog.model(id: recommended))))
        #expect(device.supports(try #require(catalog.model(id: "large-v3-v20240930_626MB"))) == large)
    }
}
