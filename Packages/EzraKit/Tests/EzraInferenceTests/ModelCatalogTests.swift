import EzraInference
import Foundation
import Testing

@Suite struct ModelCatalogTests {
    private typealias Object = [String: Any]

    // Made-up values with the right shape. The real manifest arrives in M1.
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

    private func model(_ id: String = "small", weights: Object? = nil, tokenizer: Object? = nil) -> Object {
        [
            "id": id, "languages": "english",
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
}
