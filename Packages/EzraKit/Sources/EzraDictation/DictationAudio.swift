import EzraAudio
import Synchronization

/// The audio of one dictation, and how far the final text and the drafts have come with it.
///
/// A plain value without a lock or a clock. Each function is one step that must not be torn apart, and
/// `SharedAudio` sees to that.
struct DictationAudio: Sendable {
    /// What a draft finds when it looks for audio.
    enum Look: Equatable, Sendable {
        /// - Parameter isLast: the piece is complete, so its words stay, and newer audio may wait already.
        case speech(PCM16kMono, isLast: Bool)
        /// Whisper invents text for such audio.
        case quiet
        /// The final text needs the model now, or there are no more drafts in this dictation.
        case closed
    }

    /// The waiting audio once more, in shorter pieces for the drafts. They start again at each cut of the final text, so
    /// a piece never holds audio of a chunk that is cut.
    private struct Pieces {
        /// Gets a draft again and again.
        var open: SpeechChunker
        /// Complete. Each gets one more draft, whose words stay until the chunk is done.
        var closed: [SpeechChunk]

        init(after chunker: SpeechChunker) {
            (open, closed) = chunker.following(limits: .pieces)
        }
    }

    private struct Draft {
        let start: Duration
        let end: Duration
        /// How much was recorded when it started.
        let recorded: Duration
        let isLast: Bool
    }

    private var chunker: SpeechChunker
    private(set) var sampleCount = 0
    /// Cut, and not done yet.
    private var chunksToDo = 0
    /// The user has tapped the tick or X.
    private(set) var isOver = false
    /// Nothing is transcribed any more, for example because the model has failed.
    private var isAbandoned = false

    /// Nil without drafts, and when there are no more of them.
    private var pieces: Pieces?
    private var liveText = LiveText()
    private(set) var summary = DraftSummary()
    private var drafting: Draft?
    /// Up to here, drafts have looked at the audio. More of them make sense only with more audio.
    private var seen = Duration.zero
    /// Up to here, the words of the drafts are on screen.
    private var shown = Duration.zero
    private var followsChunk = false
    private var lastDraftFailed = false

    init(limits: SpeechChunker.Limits, hasDrafts: Bool) {
        chunker = SpeechChunker(limits: limits)
        pieces = hasDrafts ? Pieces(after: chunker) : nil
    }

    private var recorded: Duration { PCM16kMono.duration(ofSamples: sampleCount) }

    // MARK: The final text

    /// Adds audio and returns the chunks it completes.
    mutating func append(_ samples: [Float]) -> [SpeechChunk] {
        sampleCount += samples.count
        let chunks = chunker.append(samples)
        chunksToDo += chunks.count
        if chunks.isEmpty {
            if let closed = pieces?.open.append(samples) { pieces?.closed += closed }
        } else if pieces != nil {
            pieces = Pieces(after: chunker)
        }
        return chunks
    }

    /// The rest, or nil if there is none.
    mutating func finish() -> SpeechChunk? {
        isOver = true
        return chunker.finish()
    }

    mutating func cancel() { isOver = true }

    mutating func abandon() { isAbandoned = true }

    /// - Parameter words: empty if nobody spoke.
    mutating func chunkIsDone(_ words: String) {
        chunksToDo -= 1
        followsChunk = true
        liveText.chunkIsDone(words)
    }

    /// More than one chunk waits for the model, so more audio would only fill the memory.
    var isFull: Bool { chunksToDo > 1 && !isOver && !isAbandoned }

    // MARK: Drafts

    var isDrafting: Bool { drafting != nil }
    var hasDrafts: Bool { pieces != nil }
    /// What no draft has looked at yet.
    var newAudio: Duration { recorded - seen }

    /// The final text has nothing to do. It comes first, so there is no draft while a chunk waits or after the tick.
    private var isIdle: Bool { chunksToDo == 0 && !isOver }

    /// How long it takes until the next look at the audio makes sense. Nil if it does now.
    func wait(for pace: DraftPace) -> Duration? {
        // A complete piece needs no more audio. But right after a failure the same would only happen again.
        if !lastDraftFailed, pieces?.closed.isEmpty == false { return nil }
        return pace.wait(forNewAudio: newAudio)
    }

    /// The audio for the next draft.
    mutating func startDraft() -> Look {
        guard isIdle, pieces != nil else { return .closed }
        while let piece = pieces?.closed.first {
            if DictationProcessor.mayContainSpeech(piece) { return start(with: piece, isLast: true) }
            pieces?.closed.removeFirst()
            liveText.wasQuiet(until: piece.end)
        }
        if let piece = pieces?.open.waiting, DictationProcessor.mayContainSpeech(piece) {
            return start(with: piece, isLast: false)
        }
        // Nobody waits for words that were not said.
        seen = recorded
        shown = recorded
        followsChunk = false
        liveText.wasQuiet(until: recorded)
        return .quiet
    }

    private mutating func start(with piece: SpeechChunk, isLast: Bool) -> Look {
        drafting = Draft(start: piece.start, end: piece.end, recorded: recorded, isLast: isLast)
        return .speech(piece.audio, isLast: isLast)
    }

    mutating func draftIsDone(_ words: String, took: Duration, isInFront: Bool) {
        guard let draft = drafting else { return }
        drafting = nil
        lastDraftFailed = false
        seen = max(seen, draft.end)
        // A chunk that was cut just before the draft ended replaces its words, and starts new pieces.
        let isInTime = isIdle
        let isNews = isInTime && draft.end > shown
        summary.drafts.append(
            .init(
                audio: draft.end - draft.start, took: took, isInFront: isInFront,
                behind: isNews ? recorded - shown : nil, followsChunk: followsChunk))
        guard isInTime else { return }
        if isNews {
            shown = draft.end
            followsChunk = false
        }
        if draft.isLast { pieces?.closed.removeFirst() }
        liveText.draftIsDone(words, from: draft.start, to: draft.end, isLast: draft.isLast)
    }

    /// A piece that is complete keeps its place, because without its words the text would have a hole.
    mutating func draftFailed(_ error: any Error) {
        seen = max(seen, drafting?.recorded ?? seen)
        drafting = nil
        lastDraftFailed = true
        summary.failures.append(nameAndNumber(of: error))
    }

    /// Its audio counts as new, because nothing came of it.
    mutating func draftWasCancelled() { drafting = nil }

    mutating func endDrafts() { pieces = nil }

    /// The text for the panel, once for each change.
    mutating func takeLiveText() -> String? { liveText.takeChange() }

    /// - Parameter time: from the cancellation of a running draft to its end.
    mutating func modelIsFree(after time: Duration) {
        summary.longestStop = max(summary.longestStop ?? .zero, time)
        if isOver { summary.stopAtTick = time }
    }
}

/// `DictationAudio` for the recorder, the final work and the drafts, which use it at the same time.
final class SharedAudio: Sendable {
    let state: Mutex<DictationAudio>

    init(limits: SpeechChunker.Limits, hasDrafts: Bool) {
        state = Mutex(DictationAudio(limits: limits, hasDrafts: hasDrafts))
    }
}
