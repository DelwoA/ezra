import EzraAudio
import Synchronization

/// The audio of one dictation, and how far the final text and the drafts have come with it.
///
/// A plain value without a lock or a clock. Each function is one step that must not be torn apart, and
/// `SharedAudio` sees to that.
struct DictationAudio: Sendable {
    /// What a draft finds when it looks for audio.
    enum Look: Equatable, Sendable {
        case speech(PCM16kMono)
        /// Whisper invents text for such audio.
        case quiet
        /// The final text needs the model now, or there are no more drafts in this dictation.
        case closed
    }

    /// Drafts that fail this often in a row end for this dictation. A single failure can be bad luck, for example at
    /// the moment when the user leaves the app.
    static let failureLimit = 2

    private var chunker: SpeechChunker
    private(set) var sampleCount = 0
    /// Cut, and not done yet.
    private var chunksToDo = 0
    /// The user has tapped the tick or X.
    private var isOver = false

    private(set) var summary = DraftSummary()
    /// How much audio the running draft was given, counted from the start of the dictation. Nil if none is running.
    private var drafting: Int?
    /// Up to here, drafts have looked at the audio. More of them make sense only with more audio.
    private var seen = 0
    /// Up to here, the words of a draft would be on screen.
    private var shown = 0
    private var followsChunk = false
    private var failuresInARow = 0
    private var areDraftsOver = false

    init(limits: SpeechChunker.Limits) {
        chunker = SpeechChunker(limits: limits)
    }

    // MARK: The final text

    /// Adds audio and returns the chunks it completes.
    mutating func append(_ samples: [Float]) -> [SpeechChunk] {
        sampleCount += samples.count
        let chunks = chunker.append(samples)
        chunksToDo += chunks.count
        return chunks
    }

    /// The rest, or nil if there is none.
    mutating func finish() -> SpeechChunk? {
        isOver = true
        return chunker.finish()
    }

    mutating func cancel() { isOver = true }

    mutating func chunkIsDone() {
        chunksToDo -= 1
        followsChunk = true
    }

    // MARK: Drafts

    var isDrafting: Bool { drafting != nil }
    /// What no draft has looked at yet.
    var newAudio: Duration { PCM16kMono.duration(ofSamples: sampleCount - seen) }

    /// The audio for the next draft. The final text comes first: nothing is given out while a chunk waits for the
    /// model, or after the tick.
    mutating func startDraft() -> Look {
        guard chunksToDo == 0, !isOver, !areDraftsOver else { return .closed }
        guard let waiting = chunker.waiting, DictationProcessor.mayContainSpeech(waiting) else {
            // Nobody waits for words that were not said.
            seen = sampleCount
            shown = sampleCount
            followsChunk = false
            return .quiet
        }
        drafting = sampleCount
        return .speech(waiting.audio)
    }

    mutating func draftIsDone(audio: Duration, took: Duration, isInFront: Bool) {
        guard let end = drafting else { return }
        summary.drafts.append(
            .init(
                audio: audio, took: took, isInFront: isInFront,
                behind: PCM16kMono.duration(ofSamples: sampleCount - shown), followsChunk: followsChunk))
        drafting = nil
        seen = end
        shown = end
        followsChunk = false
        failuresInARow = 0
    }

    mutating func draftFailed(_ error: any Error) {
        seen = drafting ?? seen
        drafting = nil
        summary.failures.append(nameAndNumber(of: error))
        failuresInARow += 1
        if failuresInARow == Self.failureLimit { endDrafts() }
    }

    mutating func endDrafts() { areDraftsOver = true }

    /// Its audio counts as new, because nothing came of it.
    mutating func draftWasCancelled() { drafting = nil }

    /// - Parameter time: from the cancellation of a running draft to its end.
    mutating func modelIsFree(after time: Duration) {
        summary.longestStop = max(summary.longestStop ?? .zero, time)
        if isOver { summary.stopAtTick = time }
    }
}

/// `DictationAudio` for the recorder, the final work and the drafts, which use it at the same time.
final class SharedAudio: Sendable {
    let state: Mutex<DictationAudio>

    init(limits: SpeechChunker.Limits) {
        state = Mutex(DictationAudio(limits: limits))
    }
}
