import EzraAudio
import EzraFormatting
import Foundation

public enum DictationError: Error, Equatable {
    case noSpeech
}

public struct Dictation: Equatable, Sendable {
    public let text: String
    public let transcript: Transcript
    public let audioDuration: Duration
    /// From the end of the recording to the finished text.
    public let latency: Duration
}

/// Turns a finished recording into the text to show or insert.
public struct DictationProcessor: Sendable {
    /// Below this a microphone delivers no sound at all, not even a quiet room. Whisper invents text for it.
    static let silence: Float = 0.001

    private let engine: any SpeechEngine

    public init(engine: any SpeechEngine) {
        self.engine = engine
    }

    public func process(
        _ audio: PCM16kMono, options: TranscriptionOptions = .init(), formatter: TranscriptFormatter
    ) async throws -> Dictation {
        let clock = ContinuousClock()
        let start = clock.now
        guard audio.samples.contains(where: { abs($0) >= Self.silence }) else {
            throw DictationError.noSpeech
        }
        let transcript = try await engine.transcribe(audio, options: options)
        let text = formatter.format(Self.removingSoundLabels(from: transcript.text))
        guard !text.isEmpty else { throw DictationError.noSpeech }
        return Dictation(
            text: text, transcript: transcript, audioDuration: audio.duration, latency: clock.now - start)
    }

    /// Whisper describes audio without speech, as in "[BLANK_AUDIO]" or "(wind blowing)". The first is never
    /// speech. Others are dropped only when nothing else was said, since people do dictate brackets.
    private static func removingSoundLabels(from text: String) -> String {
        let text = text.replacingOccurrences(of: "[BLANK_AUDIO]", with: "")
        let isOnlyLabels = text.wholeMatch(of: /(\s*(\[[^\]]*\]|\([^)]*\)|\*[^*]*\*))*\s*/) != nil
        return isOnlyLabels ? "" : text
    }
}
