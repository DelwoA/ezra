import Foundation

public struct Recording: Equatable, Sendable {
    public enum End: Equatable, Sendable {
        case stopped
        /// Reached the longest a dictation can be.
        case limit
    }

    public let duration: Duration
    public let end: End
}

public struct RecordingUpdate: Equatable, Sendable {
    /// The new audio since the last update.
    public let samples: [Float]
    /// From 0 to 1.
    public let level: Float
    /// Of the whole recording so far.
    public let duration: Duration
}

/// Takes one dictation from an audio source and passes it on piece by piece. It keeps no audio itself.
public struct DictationRecorder: Sendable {
    public static let maximumDuration = Duration.seconds(300)

    private let source: any AudioSource
    private let maximumSamples: Int

    public init(source: any AudioSource, maximumDuration: Duration = Self.maximumDuration) {
        self.source = source
        maximumSamples = Int(maximumDuration / .milliseconds(1)) * PCM16kMono.sampleRate / 1_000
    }

    /// Records until `stop`, the maximum duration, a failure or cancellation. The source is stopped in every
    /// case.
    public func record(onUpdate: @Sendable (RecordingUpdate) -> Void) async throws -> Recording {
        try Task.checkCancellation()
        let stream = try source.start()
        defer { source.stop() }
        var count = 0
        var end = Recording.End.stopped
        for try await piece in stream {
            let kept = Array(piece.prefix(maximumSamples - count))
            count += kept.count
            onUpdate(
                RecordingUpdate(
                    samples: kept, level: AudioLevel.level(of: kept),
                    duration: PCM16kMono.duration(ofSamples: count)))
            if count >= maximumSamples {
                end = .limit
                break
            }
        }
        try Task.checkCancellation()
        return Recording(duration: PCM16kMono.duration(ofSamples: count), end: end)
    }

    public func stop() {
        source.stop()
    }
}
