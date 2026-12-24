import Foundation

/// The language models that the test page can download, decoded from a manifest of their own. `ModelCatalog` stays a
/// list of speech models, so that no page can offer a language model for dictation.
public struct LanguageModelCatalog: Equatable, Sendable, Decodable {
    public let models: [LanguageModel]

    public enum ValidationError: Error, Equatable {
        case notOneFile(model: String)
    }

    private enum CodingKeys: CodingKey {
        case models
    }

    /// The manifest that ships with the app. `scripts/update-model-manifest.py` writes it.
    public static func bundled() throws -> LanguageModelCatalog {
        guard let url = Bundle.module.url(forResource: "language-models", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try JSONDecoder().decode(LanguageModelCatalog.self, from: Data(contentsOf: url))
    }

    public init(from decoder: any Decoder) throws {
        models = try decoder.container(keyedBy: CodingKeys.self).decode([LanguageModel].self, forKey: .models)
        for model in models {
            try ModelCatalog.validate(model.weights, model: model.id)
            guard model.weights.files.count == 1 else { throw ValidationError.notOneFile(model: model.id) }
        }
    }
}

public struct LanguageModel: DownloadableModel, Decodable {
    private static let folder = "weights"

    /// Different from the id of every speech model, because both kinds share one storage folder.
    public let id: String
    public let name: String
    /// One GGUF file, which holds the tokenizer too.
    public let weights: ModelCatalog.Source

    public var parts: [ModelPart] { [ModelPart(folder: Self.folder, source: weights)] }

    /// The model file in the folder of an installed model.
    public func file(in folder: URL) -> URL {
        folder.appending(path: "\(Self.folder)/\(weights.files[0].path)")
    }

    public var sha256: String { weights.files[0].sha256 }

    /// A rough limit until an iPhone has shown the real one: the weights once, and 300 MB for the engine's own
    /// buffers.
    public var estimatedPeakMemory: Int64 { downloadSize + 300_000_000 }
}
