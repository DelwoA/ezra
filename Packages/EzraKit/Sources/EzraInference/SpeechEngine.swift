import EzraAudio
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

public struct TranscriptionOptions: Equatable, Sendable {
    /// A Whisper language code such as "en".
    public var language: String
    /// For a look at words that are still being spoken: one short attempt, which the final text replaces. What that
    /// means is up to the engine.
    public var isDraft: Bool

    public init(language: String = "en", isDraft: Bool = false) {
        self.language = language
        self.isDraft = isDraft
    }
}

public struct Transcript: Equatable, Sendable {
    public struct Segment: Equatable, Sendable {
        /// Seconds from the start of the audio.
        public let start: TimeInterval
        public let end: TimeInterval
        public let text: String

        public init(start: TimeInterval, end: TimeInterval, text: String) {
            self.start = start
            self.end = end
            self.text = text
        }
    }

    public let text: String
    public let segments: [Segment]

    public init(text: String, segments: [Segment] = []) {
        self.text = text
        self.segments = segments
    }
}
