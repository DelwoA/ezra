import CryptoKit
import Foundation

@testable import EzraInference

/// A tiny made-up model with real hashes, and a folder that goes away with the test.
enum TestModel {
    static let contents: [String: Data] = [
        "weights/config.json": Data("weights config".utf8),
        // Two halves that differ, so that a wrong resume cannot give the right hash.
        "weights/Encoder.mlmodelc/weights/weight.bin": Data(
            (0..<400_000).map { UInt8(truncatingIfNeeded: $0 &* 31 ^ $0 >> 8) }),
        "tokenizer/config.json": Data("tokenizer config".utf8),
        "tokenizer/tokenizer.json": Data("the tokenizer".utf8),
        "tokenizer/tokenizer_config.json": Data("its config".utf8),
    ]

    static func catalog(
        ids: [String] = ["test"], commit: String = String(repeating: "a1", count: 20)
    ) throws -> ModelCatalog {
        func source(_ part: String) -> [String: Any] {
            let files = contents.keys.filter { $0.hasPrefix("\(part)/") }.sorted().map { name in
                [
                    "path": String(name.dropFirst(part.count + 1)), "size": contents[name]!.count,
                    "sha256": SHA256.hash(data: contents[name]!).map { String(format: "%02x", $0) }.joined(),
                ] as [String: Any]
            }
            return [
                "repository": "example/\(part)", "commit": commit,
                "folder": part == "weights" ? "folder" : "",
                "files": files,
            ]
        }
        let models = ids.map { id in
            [
                "id": id, "name": "Test", "size": "tiny", "languages": "english", "minimumMemory": 0,
                "weights": source("weights"), "tokenizer": source("tokenizer"),
            ] as [String: Any]
        }
        return try JSONDecoder().decode(
            ModelCatalog.self, from: JSONSerialization.data(withJSONObject: ["models": models]))
    }

    static func model(commit: String = String(repeating: "a1", count: 20)) throws -> ModelCatalog.Model {
        try catalog(commit: commit).models[0]
    }

    /// For tests that never look at the files.
    static func installed() -> InstalledModel {
        InstalledModel(model: try! model(), folder: URL(filePath: "/nowhere"))
    }

    static let weight = "weights/Encoder.mlmodelc/weights/weight.bin"
}

final class TemporaryFolder: Sendable {
    let url = FileManager.default.temporaryDirectory.appending(path: "model-tests-\(UUID())")
    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }
}

/// Copies files from memory. Tests change `contents` to damage a download.
actor FakeTransport: FileTransport {
    private let root: URL
    var contents: [String: Data]
    private(set) var requests: [FileRequest] = []

    init(root: URL, contents: [String: Data] = TestModel.contents) {
        self.root = root
        self.contents = contents
    }

    func replace(_ name: String, with data: Data?) { contents[name] = data }
    func forgetRequests() { requests = [] }

    func download(_ request: FileRequest, progress: @escaping @Sendable (Int64) -> Void) async throws {
        requests.append(request)
        let name = request.destination.split(separator: "/").dropFirst(2).joined(separator: "/")
        guard let data = contents[name] else { throw DownloadError.http(status: 404) }
        let destination = root.appending(path: request.destination)
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        progress(Int64(data.count / 2))
        try data.write(to: destination)
    }
}
