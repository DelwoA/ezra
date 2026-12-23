import Foundation

public struct Recording: Equatable, Sendable {
    public enum End: Equatable, Sendable {
        case stopped
        /// Reached the longest a dictation can be.
        case limit
    }

    public let audio: PCM16kMono
    public let end: End
}

public struct RecordingUpdate: Equatable, Sendable {
    /// From 0 to 1.
    public let level: Float
    public let duration: Duration
}

/// Collects one dictation from an audio source. The audio stays in memory and is never written to disk.
public struct DictationRecorder: Sendable {
    public static let maximumDuration = Duration.seconds(300)

    private let source: any AudioSource
    private let maximumSamples: Int

    public init(source: any AudioSource, maximumDuration: Duration = Self.maximumDuration) {
        self.source = source
        maximumSamples = Int(maximumDuration / .milliseconds(1)) * PCM16kMono.sampleRate / 1_000
    }

    /// Records until `stop`, the maximum duration, a failure or cancellation. The source is stopped in every
    /// case. A failure or cancellation discards the audio.
    public func record(onUpdate: @Sendable (RecordingUpdate) -> Void = { _ in }) async throws -> Recording {
        try Task.checkCancellation()
        let stream = try source.start()
        defer { source.stop() }
        var audio = PCM16kMono(samples: [])
        var end = Recording.End.stopped
        for try await piece in stream {
            let kept = piece.prefix(maximumSamples - audio.samples.count)
            audio.samples.append(contentsOf: kept)
            onUpdate(RecordingUpdate(level: AudioLevel.level(of: kept), duration: audio.duration))
            if audio.samples.count >= maximumSamples {
                end = .limit
                break
            }
        }
        try Task.checkCancellation()
        return Recording(audio: audio, end: end)
    }

    public func stop() {
        source.stop()
    }
}
