import EzraAudio
import Foundation

/// Turns audio into text. The rest of the app knows only this protocol, so the engine can be replaced.
///
/// Cancelling the calling task cancels the work.
public protocol SpeechEngine: Sendable {
    func prepare(_ model: InstalledModel) async throws
    func transcribe(_ audio: PCM16kMono, options: TranscriptionOptions) async throws -> Transcript
    func unload() async
}

public enum SpeechEngineError: Error, Equatable {
    /// `transcribe` was called without a prepared model.
    case notPrepared
}

/// A model whose files are on this phone and have been verified.
public struct InstalledModel: Equatable, Sendable {
    public let id: String
    public let modelFolder: URL
    /// Separate from the model folder, because both contain a `config.json`.
    public let tokenizerFolder: URL

    public init(id: String, modelFolder: URL, tokenizerFolder: URL) {
        self.id = id
        self.modelFolder = modelFolder
        self.tokenizerFolder = tokenizerFolder
    }
}

public struct TranscriptionOptions: Equatable, Sendable {
    /// A Whisper language code such as "en".
    public var language: String

    public init(language: String = "en") {
        self.language = language
    }
}

public struct Transcript: Equatable, Sendable {
    public let text: String

    public init(text: String) {
        self.text = text
    }
}
