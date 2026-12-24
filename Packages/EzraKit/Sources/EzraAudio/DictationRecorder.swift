import Foundation

public struct Recording: Equatable, Sendable {
    public enum End: Equatable, Sendable {
        case stopped
        /// Reached the longest a dictation can be.
        case limit
        /// The sound ended by itself, as with a phone call. What was said until then is there.
        case cutOff
    }

    public let duration: Duration
    public let end: End
}

public struct RecordingUpdate: Equatable, Sendable {
    /// The new audio since the last update.
    public let samples: [Float]
    /// From 0 to 1. Nil while nothing but zeros has come for a while. A muted headset can send them, and so can a
    /// microphone that no longer hears anything. The recording goes on, but nobody should believe that it hears.
    public let level: Float?
    /// Of the whole recording so far.
    public let duration: Duration
}

/// Takes one dictation from an audio source and passes it on piece by piece. It keeps no audio itself.
public struct DictationRecorder: Sendable {
    public static let maximumDuration = Duration.seconds(300)
    /// A recording that is cut off before this holds no word: the moment before the tap, and 0.3 seconds after it.
    static let shortestCutOff = WarmSource.preRoll + .milliseconds(300)
    /// A microphone that works is never quite silent, not even in a quiet room.
    static let longestSilence = Duration.seconds(3)

    private let source: any AudioSource
    private let maximumSamples: Int

    public init(source: any AudioSource, maximumDuration: Duration = Self.maximumDuration) {
        self.source = source
        maximumSamples = PCM16kMono.samples(in: maximumDuration)
    }

    /// Records until `stop`, the maximum duration, a failure of the source or cancellation. The source is stopped in
    /// every case. A failure ends the recording early and is thrown only if there is too little sound to use.
    public func record(onUpdate: @Sendable (RecordingUpdate) -> Void) async throws -> Recording {
        try Task.checkCancellation()
        let stream = try source.start()
        defer { source.stop() }
        var count = 0
        var zeros = 0
        var end = Recording.End.stopped
        do {
            for try await piece in stream {
                let kept = Array(piece.prefix(maximumSamples - count))
                count += kept.count
                zeros = kept.allSatisfy { $0 == 0 } ? zeros + kept.count : 0
                let isDead = zeros >= PCM16kMono.samples(in: Self.longestSilence)
                onUpdate(
                    RecordingUpdate(
                        samples: kept, level: isDead ? nil : AudioLevel.level(of: kept),
                        duration: PCM16kMono.duration(ofSamples: count)))
                if count >= maximumSamples {
                    end = .limit
                    break
                }
            }
        } catch {
            guard count >= PCM16kMono.samples(in: Self.shortestCutOff) else { throw error }
            end = .cutOff
        }
        try Task.checkCancellation()
        return Recording(duration: PCM16kMono.duration(ofSamples: count), end: end)
    }

    public func stop() {
        source.stop()
    }
}
