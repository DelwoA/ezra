/// Audio in the one format Whisper accepts: 16 kHz, mono, 32-bit float.
public struct PCM16kMono: Equatable, Sendable {
    public static let sampleRate = 16_000

    public var samples: [Float]

    public init(samples: [Float]) {
        self.samples = samples
    }

    public var duration: Duration {
        .milliseconds(samples.count * 1_000 / Self.sampleRate)
    }
}
