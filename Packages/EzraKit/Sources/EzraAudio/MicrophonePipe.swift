import AVFAudio
import Synchronization

/// Takes the microphone's buffers on the audio thread, converts them and passes them on. It also notices when no more
/// arrive, because iOS does not always say that it stopped the microphone.
final class MicrophonePipe<PipeClock: Clock>: Sendable where PipeClock.Duration == Duration {
    /// A microphone that works leaves a tenth of a second between two buffers.
    static var longestGap: Duration { .seconds(3) }

    private struct State {
        /// Nil once the pipe is closed.
        var converter: SampleConverter?
        /// Taken where the buffer arrives. A slow iPhone can read the sound much later, and that must not look like a
        /// dead microphone.
        var lastBufferAt: PipeClock.Instant?
    }

    private let state: Mutex<State>
    private let continuation: AsyncThrowingStream<[Float], any Error>.Continuation
    private let clock: PipeClock

    /// - Parameter clock: has to run while iOS pauses the app, because the microphone is off then.
    init(
        _ converter: SampleConverter, _ continuation: AsyncThrowingStream<[Float], any Error>.Continuation,
        clock: PipeClock
    ) {
        state = Mutex(State(converter: converter))
        self.continuation = continuation
        self.clock = clock
    }

    func push(_ buffer: AVAudioPCMBuffer) {
        do {
            let samples = try state.withLock { state in
                state.lastBufferAt = clock.now
                return try state.converter?.convert(buffer)
            }
            if let samples, !samples.isEmpty { continuation.yield(samples) }
        } catch {
            continuation.finish(throwing: error)
        }
    }

    /// Returns true once no buffer has arrived for `longestGap`, and false if the pipe is closed or the task is
    /// cancelled before.
    func waitForSilence() async -> Bool {
        // There may never be a first buffer.
        let start = clock.now
        while !Task.isCancelled {
            let last = state.withLock { $0.converter == nil ? nil : $0.lastBufferAt ?? start }
            guard let last else { return false }
            let end = last.advanced(by: Self.longestGap)
            guard clock.now < end else { return true }
            try? await clock.sleep(until: end, tolerance: nil)
        }
        return false
    }

    /// The reader still gets everything that arrived before.
    func close(with error: AudioError?) {
        let rest = state.withLock { state in
            defer { state.converter = nil }
            return try? state.converter?.finish()
        }
        if let rest, !rest.isEmpty { continuation.yield(rest) }
        continuation.finish(throwing: error)
    }
}
