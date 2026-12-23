import Foundation

/// The models Ezra can download, decoded from a manifest in the repository.
///
/// Decoding checks the manifest, so a catalog that exists is safe to download from: every file has a hash,
/// every source is pinned to a commit, and no path can leave the model's folder.
public struct ModelCatalog: Equatable, Sendable, Decodable {
    public let models: [Model]

    public struct Model: Equatable, Sendable, Decodable {
        public enum Languages: String, Sendable, Decodable {
            case english
            case multilingual
        }

        public let id: String
        public let languages: Languages
        public let weights: Source
        /// WhisperKit downloads a missing tokenizer even with `download: false`, so it is part of the model.
        public let tokenizer: Source

        public var downloadSize: Int64 {
            (weights.files + tokenizer.files).reduce(0) { $0 + $1.size }
        }
    }

    /// Files from one Hugging Face repository at one commit.
    public struct Source: Equatable, Sendable, Decodable {
        public let repository: String
        public let commit: String
        /// The folder in the repository that holds the files. Empty for the top level.
        public let folder: String
        public let files: [File]
    }

    public struct File: Equatable, Sendable, Decodable {
        /// Relative to the source's folder.
        public let path: String
        public let size: Int64
        public let sha256: String
    }

    public enum ValidationError: Error, Equatable {
        case duplicateModel(id: String)
        case notACommit(model: String, value: String)
        case noFiles(model: String)
        case unsafePath(model: String, path: String)
        case duplicateFile(model: String, path: String)
        case invalidSize(model: String, path: String)
        case invalidHash(model: String, path: String)
        case missingTokenizerFile(model: String, path: String)
    }

    public static let requiredTokenizerFiles = ["config.json", "tokenizer.json", "tokenizer_config.json"]

    private enum CodingKeys: CodingKey {
        case models
    }

    public init(from decoder: any Decoder) throws {
        models = try decoder.container(keyedBy: CodingKeys.self).decode([Model].self, forKey: .models)
        try validate()
    }

    private func validate() throws(ValidationError) {
        var ids: Set<String> = []
        for model in models {
            guard ids.insert(model.id).inserted else { throw .duplicateModel(id: model.id) }
            try Self.validate(model.weights, model: model.id)
            try Self.validate(model.tokenizer, model: model.id)
            for name in Self.requiredTokenizerFiles
            where !model.tokenizer.files.contains(where: { $0.path == name }) {
                throw .missingTokenizerFile(model: model.id, path: name)
            }
        }
    }

    private static func validate(_ source: Source, model: String) throws(ValidationError) {
        guard isLowercaseHex(source.commit, length: 40) else {
            throw .notACommit(model: model, value: source.commit)
        }
        guard !source.files.isEmpty else { throw .noFiles(model: model) }
        guard source.folder.isEmpty || isSafe(source.folder) else {
            throw .unsafePath(model: model, path: source.folder)
        }
        var paths: Set<String> = []
        for file in source.files {
            guard isSafe(file.path) else { throw .unsafePath(model: model, path: file.path) }
            guard paths.insert(file.path).inserted else {
                throw .duplicateFile(model: model, path: file.path)
            }
            guard file.size > 0 else { throw .invalidSize(model: model, path: file.path) }
            guard isLowercaseHex(file.sha256, length: 64) else {
                throw .invalidHash(model: model, path: file.path)
            }
        }
    }

    /// Rejects absolute paths, "..", "." and empty parts.
    private static func isSafe(_ path: String) -> Bool {
        path.split(separator: "/", omittingEmptySubsequences: false)
            .allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }

    private static func isLowercaseHex(_ value: String, length: Int) -> Bool {
        value.utf8.count == length
            && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}
