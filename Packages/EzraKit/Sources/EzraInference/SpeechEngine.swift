import EzraAudio
import EzraDictation
import Foundation

/// Turns audio into text. The rest of the app knows only this protocol, so the engine can be replaced.
///
/// Cancelling the calling task cancels the work. The call returns only once the model has stopped. Callers must not
/// transcribe twice at once.
public protocol SpeechEngine: Sendable {
    func prepare(_ model: InstalledModel) async throws
    func transcribe(_ audio: PCM16kMono, options: TranscriptionOptions) async throws -> Transcript
    func unload() async
}

public enum SpeechEngineError: Error, Equatable {
    /// `transcribe` was called without a prepared model.
    case notPrepared
}

/// A model whose files are on this phone and were verified when they were installed.
public struct InstalledModel: Equatable, Sendable {
    public let model: ModelCatalog.Model
    /// Holds the model folder and the tokenizer folder. They are separate, because both have a `config.json`.
    public let folder: URL

    public init(model: ModelCatalog.Model, folder: URL) {
        self.model = model
        self.folder = folder
    }

    public var modelFolder: URL { folder.appending(path: ModelCatalog.Part.weights.rawValue) }
    public var tokenizerFolder: URL { folder.appending(path: ModelCatalog.Part.tokenizer.rawValue) }
}
