import Foundation
import Testing

@testable import EzraInference

@Suite struct LanguageModelCatalogTests {
    /// Catches a shared id: both kinds are in one storage folder, so installing or deleting one would overwrite or
    /// delete the other.
    @Test func noLanguageModelHasTheIdOfASpeechModel() throws {
        let speech = Set(try ModelCatalog.bundled().models.map(\.id))
        let language = try LanguageModelCatalog.bundled().models.map(\.id)
        #expect(!language.isEmpty)
        #expect(speech.isDisjoint(with: language))
        #expect(Set(language).count == language.count)
    }

    /// Catches a manifest that would download more than the size the page shows, such as a second file or the part
    /// for pictures, or that follows a branch.
    @Test func aModelIsOneFileAtOneCommit() throws {
        let model = try #require(LanguageModelCatalog.bundled().models.first)
        #expect(model.downloadSize == 532_517_120)
        #expect(model.file(in: URL(filePath: "/m")).path == "/m/weights/Qwen3.5-0.8B-Q4_K_M.gguf")

        let file: [String: Any] = ["path": "a.gguf", "size": 1, "sha256": String(repeating: "0f", count: 32)]
        let second = file.merging(["path": "mmproj.gguf"]) { $1 }
        func decode(commit: String, files: [[String: Any]]) throws {
            let source: [String: Any] = [
                "repository": "example/r", "commit": commit, "folder": "", "files": files,
            ]
            let models = [["id": "x", "name": "X", "weights": source]]
            _ = try JSONDecoder().decode(
                LanguageModelCatalog.self, from: JSONSerialization.data(withJSONObject: ["models": models]))
        }
        let commit = String(repeating: "a1", count: 20)
        try decode(commit: commit, files: [file])
        #expect(throws: LanguageModelCatalog.ValidationError.notOneFile(model: "x")) {
            try decode(commit: commit, files: [file, second])
        }
        #expect(throws: ModelCatalog.ValidationError.notACommit(model: "x", value: "main")) {
            try decode(commit: "main", files: [file])
        }
    }
}
