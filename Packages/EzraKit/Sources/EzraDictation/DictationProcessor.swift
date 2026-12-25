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

/// Turns one dictation into the text to show or insert. It transcribes finished chunks while the recording
/// goes on, so that little work is left at the end, and drops the audio of each chunk after that.
///
/// The model does one thing at a time. When a chunk is ready, a running draft is cancelled, and the chunk starts once
/// the draft has stopped. The words of the drafts go to `Drafts.show` and never into the result.
public final class DictationProcessor: Sendable {
    /// Below this a microphone delivers no sound at all, not even a quiet room. Whisper invents text for it.
    static let silence: Float = 0.001

    private let audio: SharedAudio
    private let chunks: AsyncStream<SpeechChunk>.Continuation
    private let work: Task<Transcript, any Error>
    private let drafts: Drafts?

    /// Ends when nothing of this dictation, or of those before it, uses the model any more. That is after `finish` or
    /// `cancel`, which can come before a step of the model has ended. For the `previous` of the next dictation.
    public let modelIsFree: Task<Void, Never>

    /// - Parameters:
    ///   - previous: the `modelIsFree` of the dictation before. Audio is taken at once, but the model is used only
    ///     after this has ended.
    ///   - drafts: nil for a dictation without drafts.
    ///   - transcribe: called for one chunk after another, never for two at once, and never during a draft.
    public init(
        limits: SpeechChunker.Limits = .init(), previous: Task<Void, Never>? = nil, drafts: Drafts? = nil,
        transcribe: @escaping @Sendable (PCM16kMono) async throws -> Transcript
    ) {
        let audio = SharedAudio(limits: limits, hasDrafts: drafts != nil)
        let runner = drafts.map { DraftRunner(drafts: $0, audio: audio, previous: previous) }
        let (stream, continuation) = AsyncStream.makeStream(of: SpeechChunk.self)
        let work = Task {
            // However it ends. Without this, the task that shows the words would keep them and the audio until the app
            // closes. And when a chunk fails while the user still speaks, nothing more is transcribed.
            defer {
                runner?.end()
                audio.state.withLock { $0.abandon() }
            }
            var parts: [Transcript] = []
            var drafting = runner?.start()
            for await chunk in stream {
                await runner?.stop(drafting)
                var words = ""
                if Self.mayContainSpeech(chunk) {
                    await previous?.value
                    let part = Self.cleaned(try await transcribe(chunk.audio), startingAt: chunk.start)
                    parts.append(part)
                    words = Self.words(in: part)
                }
                audio.state.withLock { [words] in $0.chunkIsDone(words) }
                drafting = runner?.start()
            }
            await runner?.stop(drafting)
            try Task.checkCancellation()
            return Self.joined(parts)
        }
        self.audio = audio
        chunks = continuation
        self.work = work
        self.drafts = drafts
        modelIsFree = Task {
            await previous?.value
            _ = await work.result
        }
    }

    /// What the drafts showed so far. Nil without drafts. Complete once `finish` has returned.
    public var draftSummary: DraftSummary? {
        guard let drafts else { return nil }
        var summary = audio.state.withLock { $0.summary }
        summary.end = drafts.health.end
        return summary
    }

    /// Adds audio, in the order it was recorded.
    public func append(_ samples: [Float]) {
        audio.state.withLock { audio in
            for chunk in audio.append(samples) { chunks.yield(chunk) }
        }
    }

    /// For audio that comes faster than somebody speaks, as from a file. Returns once the model has nearly caught up, or
    /// takes nothing more.
    public func waitForRoom() async {
        while audio.state.withLock({ $0.isFull }), !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// Transcribes what is left and returns the whole text. Call once. Cancelled, it throws at once, also while a step of
    /// the model goes on (see `modelIsFree`).
    public func finish(formatter: TranscriptFormatter) async throws -> Dictation {
        let clock = ContinuousClock()
        let start = clock.now
        let sampleCount = audio.state.withLock { audio in
            if let rest = audio.finish() { chunks.yield(rest) }
            return audio.sampleCount
        }
        chunks.finish()
        let transcript = try await withTaskCancellationHandler {
            try await work.valueUnlessCancelled()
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
        audio.state.withLock { $0.cancel() }
        chunks.finish()
        work.cancel()
    }

    // MARK: Chunks

    static func mayContainSpeech(_ chunk: SpeechChunk) -> Bool {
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

    /// What was said, without sound labels and without spaces at the ends. Empty if nothing was.
    static func words(in transcript: Transcript) -> String {
        removingSoundLabels(from: transcript.text).trimmingCharacters(in: .whitespacesAndNewlines)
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

extension Task where Success: Sendable {
    /// Its value, or an error as soon as whoever waits here is cancelled. This task may go on then: Core ML cannot stop a
    /// load, which takes a minute the first time.
    func valueUnlessCancelled() async throws -> Success {
        let (values, continuation) = AsyncThrowingStream.makeStream(of: Success.self)
        Task<Void, Never> {
            switch await self.result {
            case .success(let value):
                continuation.yield(value)
                continuation.finish()
            case .failure(let error): continuation.finish(throwing: error)
            }
        }
        for try await value in values { return value }
        throw _Concurrency.CancellationError()
    }
}
