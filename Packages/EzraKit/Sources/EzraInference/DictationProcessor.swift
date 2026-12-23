import EzraAudio
import EzraFormatting
import Foundation
import Synchronization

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

/// Turns one dictation into the text to show or insert. It transcribes finished chunks while the recording
/// goes on, so that little work is left at the end, and drops the audio of each chunk after that.
public final class DictationProcessor: Sendable {
    /// Below this a microphone delivers no sound at all, not even a quiet room. Whisper invents text for it.
    static let silence: Float = 0.001

    private struct Input {
        var chunker: SpeechChunker
        var sampleCount = 0
    }

    private let input: Mutex<Input>
    private let chunks: AsyncStream<SpeechChunk>.Continuation
    private let work: Task<Transcript, any Error>

    /// - Parameter transcribe: called for one chunk after another, never for two at once.
    public init(
        limits: SpeechChunker.Limits = .init(),
        transcribe: @escaping @Sendable (PCM16kMono) async throws -> Transcript
    ) {
        input = Mutex(Input(chunker: SpeechChunker(limits: limits)))
        let (stream, continuation) = AsyncStream.makeStream(of: SpeechChunk.self)
        chunks = continuation
        work = Task {
            var parts: [Transcript] = []
            for await chunk in stream where Self.mayContainSpeech(chunk) {
                let part = try await transcribe(chunk.audio)
                parts.append(Self.cleaned(part, startingAt: chunk.start))
            }
            try Task.checkCancellation()
            return Self.joined(parts)
        }
    }

    /// Adds audio, in the order it was recorded.
    public func append(_ samples: [Float]) {
        input.withLock { input in
            input.sampleCount += samples.count
            for chunk in input.chunker.append(samples) { chunks.yield(chunk) }
        }
    }

    /// Transcribes what is left and returns the whole text. Call once.
    public func finish(formatter: TranscriptFormatter) async throws -> Dictation {
        let clock = ContinuousClock()
        let start = clock.now
        let sampleCount = input.withLock { input in
            if let rest = input.chunker.finish() { chunks.yield(rest) }
            return input.sampleCount
        }
        chunks.finish()
        let transcript = try await withTaskCancellationHandler {
            try await work.value
        } onCancel: {
            work.cancel()
        }
        let text = formatter.format(transcript.text)
        guard !text.isEmpty else { throw DictationError.noSpeech }
        return Dictation(
            text: text, transcript: transcript, audioDuration: PCM16kMono.duration(ofSamples: sampleCount),
            latency: clock.now - start)
    }

    /// Stops the work and drops the audio. Does nothing after `finish` has returned.
    public func cancel() {
        chunks.finish()
        work.cancel()
    }

    // MARK: Chunks

    private static func mayContainSpeech(_ chunk: SpeechChunk) -> Bool {
        !chunk.isQuiet && chunk.audio.samples.contains { abs($0) >= silence }
    }

    /// Sound labels go chunk by chunk, because one chunk may hold only noise.
    private static func cleaned(_ transcript: Transcript, startingAt start: Duration) -> Transcript {
        let offset = start / .seconds(1)
        return Transcript(
            text: removingSoundLabels(from: transcript.text),
            segments: transcript.segments.map {
                .init(start: $0.start + offset, end: $0.end + offset, text: $0.text)
            })
    }

    private static func joined(_ parts: [Transcript]) -> Transcript {
        let texts = parts.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
        return Transcript(
            text: texts.filter { !$0.isEmpty }.joined(separator: " "), segments: parts.flatMap(\.segments))
    }

    /// Whisper describes audio without speech, as in "[BLANK_AUDIO]" or "(wind blowing)". The first is never
    /// speech. Others are dropped only when nothing else was said, since people do dictate brackets.
    private static func removingSoundLabels(from text: String) -> String {
        let text = text.replacingOccurrences(of: "[BLANK_AUDIO]", with: "")
        let isOnlyLabels = text.wholeMatch(of: /(\s*(\[[^\]]*\]|\([^)]*\)|\*[^*]*\*))*\s*/) != nil
        return isOnlyLabels ? "" : text
    }
}
