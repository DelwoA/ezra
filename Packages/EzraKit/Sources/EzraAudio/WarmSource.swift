import Synchronization

/// Keeps a microphone on between dictations, so that the next one can start while the app is in the
/// background. A capture flag decides whether audio is passed on. Outside a dictation only the last 0.4 seconds
/// stay in memory. This writes nothing to the disk: `SoundWriter` does, and only what a dictation passes on.
public final class WarmSource: AudioSource {
    /// What was heard just before a dictation starts, so that its first word is not cut off.
    public static let preRoll = Duration.milliseconds(400)

    private typealias Capture = AsyncThrowingStream<[Float], any Error>.Continuation

    private struct State {
        /// Counts how often the microphone was opened. A pump of an earlier opening must not touch this one.
        var opening = 0
        var isOpen = false
        var recent: [Float] = []
        /// The capture flag: audio is kept only while this is set.
        var capture: Capture?
    }

    private let base: any AudioSource
    private let state = Mutex(State())
    private let onFailure: @Sendable () -> Void

    /// - Parameter onFailure: called when the microphone ended by itself, as with a phone call.
    public init(_ base: any AudioSource, onFailure: @escaping @Sendable () -> Void = {}) {
        self.base = base
        self.onFailure = onFailure
    }

    public var isOpen: Bool { state.withLock { $0.isOpen } }
    public var isCapturing: Bool { state.withLock { $0.capture != nil } }
    /// Audio that is kept although no dictation is running.
    var recentSamples: [Float] { state.withLock { $0.recent } }

    /// Turns the microphone on. Does nothing if it is on already.
    public func open() throws {
        guard !isOpen else { return }
        let stream = try base.start()
        let opening = state.withLock { state in
            state = State(opening: state.opening + 1, isOpen: true)
            return state.opening
        }
        Task { [weak self] in
            var failure: any Error = AudioError.microphoneUnavailable
            do {
                for try await piece in stream { self?.receive(piece, opening: opening) }
            } catch {
                failure = error
            }
            self?.baseEnded(opening: opening, failure: failure)
        }
    }

    /// Turns the microphone off. A running dictation keeps what it has.
    public func close() {
        end(opening: nil, failure: nil)
    }

    // MARK: AudioSource, for one dictation

    /// Raises the capture flag. The microphone must be on.
    public func start() throws -> AsyncThrowingStream<[Float], any Error> {
        let (stream, continuation) = AsyncThrowingStream<[Float], any Error>.makeStream()
        try state.withLock { state in
            guard state.isOpen else { throw AudioError.microphoneUnavailable }
            state.capture?.finish()
            state.capture = continuation
            if !state.recent.isEmpty { continuation.yield(state.recent) }
            state.recent = []
        }
        return stream
    }

    /// Lowers the capture flag. The microphone stays on.
    public func stop() {
        state.withLock { state in
            state.capture?.finish()
            state.capture = nil
        }
    }

    // MARK: The microphone's audio

    private func receive(_ piece: [Float], opening: Int) {
        state.withLock { state in
            guard state.isOpen, state.opening == opening else { return }
            if let capture = state.capture {
                capture.yield(piece)
            } else {
                state.recent = Array(
                    (state.recent + piece).suffix(PCM16kMono.samples(in: Self.preRoll)))
            }
        }
    }

    private func baseEnded(opening: Int, failure: any Error) {
        if end(opening: opening, failure: failure) { onFailure() }
    }

    /// Returns false if this opening had already ended.
    @discardableResult
    private func end(opening: Int?, failure: (any Error)?) -> Bool {
        let ended = state.withLock { state in
            guard state.isOpen, opening == nil || opening == state.opening else { return false }
            state.capture?.finish(throwing: failure)
            state = State(opening: state.opening)
            return true
        }
        if ended { base.stop() }
        return ended
    }
}
