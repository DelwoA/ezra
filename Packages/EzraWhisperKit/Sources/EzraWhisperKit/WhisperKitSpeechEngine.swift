import EzraAudio
import EzraDictation
import EzraInference
import Foundation
// WhisperKit is built in Swift 5 mode, and its main class is not Sendable. This actor is its only owner.
@preconcurrency import WhisperKit

/// Runs Whisper on this phone. Nothing here may use the network or log what was said.
public actor WhisperKitSpeechEngine: SpeechEngine {
    private var whisper: WhisperKit?

    public init() {}

    public func prepare(_ model: InstalledModel) async throws {
        // First, so that two models are never in memory together.
        await unload()
        // Must come before WhisperKit sees the files: it answers a bad tokenizer with a download.
        try model.preflight()
        let whisper = try await WhisperKit(.offline(for: model))
        try Task.checkCancellation()
        self.whisper = whisper
    }

    public func transcribe(_ audio: PCM16kMono, options: EzraDictation.TranscriptionOptions) async throws
        -> Transcript
    {
        guard let whisper else { throw SpeechEngineError.notPrepared }
        let results = try await whisper.transcribe(
            audioArray: audio.samples,
            decodeOptions: options.isDraft
                ? .draft(language: options.language, audio: audio.duration)
                : .dictation(language: options.language))
        try Task.checkCancellation()
        let segments = results.flatMap(\.segments).map {
            Transcript.Segment(start: TimeInterval($0.start), end: TimeInterval($0.end), text: $0.text)
        }
        return Transcript(text: results.map(\.text).joined(separator: " "), segments: segments)
    }

    public func unload() async {
        let unused = whisper
        whisper = nil
        await unused?.unloadModels()
    }
}

extension DecodingOptions {
    static func dictation(language: String) -> DecodingOptions {
        DecodingOptions(
            verbose: false,
            language: language,
            skipSpecialTokens: true,
            // One window after another. Splitting at pauses drops a piece that fails, without an error.
            chunkingStrategy: ChunkingStrategy.none)
    }

    /// As for the final text, but with less work, because the next draft or the final text replaces it.
    static func draft(language: String, audio: Duration) -> DecodingOptions {
        var options = dictation(language: language)
        // Fewer tokens, and one window is enough: without timestamps, WhisperKit goes on after the whole window.
        options.withoutTimestamps = true
        // WhisperKit would repeat a weak result up to five times.
        options.temperatureFallbackCount = 0
        // For text that repeats itself without an end. Fast speech has four to five tokens a second.
        options.sampleLength = min(options.sampleLength, 10 + Int(audio / .seconds(1) * 8))
        return options
    }
}
