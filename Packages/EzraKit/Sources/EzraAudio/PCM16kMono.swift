/// Audio in the one format Whisper accepts: 16 kHz, mono, 32-bit float.
public struct PCM16kMono: Equatable, Sendable {
    public static let sampleRate = 16_000

    public var samples: [Float]

    public init(samples: [Float]) {
        self.samples = samples
    }

    public var duration: Duration { Self.duration(ofSamples: samples.count) }

    public static func duration(ofSamples count: Int) -> Duration {
        .milliseconds(count * 1_000 / sampleRate)
    }

    static func samples(in duration: Duration) -> Int {
        Int(duration / .milliseconds(1)) * sampleRate / 1_000
    }
}
