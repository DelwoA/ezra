/// A part of a recording that can be transcribed while the rest is still being spoken.
public struct SpeechChunk: Equatable, Sendable {
    public let audio: PCM16kMono
    /// From the start of the recording.
    public let start: Duration
    public var end: Duration { start + audio.duration }
    /// Nothing here comes near the loudness of the speech before it. Whisper invents text for such audio.
    public let isQuiet: Bool
}

/// Splits a recording at pauses. Every sample ends up in exactly one chunk, in order.
///
/// Whisper hears 30 seconds at a time, so a chunk is never longer than that. Memory holds one chunk.
public struct SpeechChunker: Sendable {
    public struct Limits: Equatable, Sendable {
        /// Shorter chunks cost more, because Whisper always works on 30 seconds, and give it less context.
        public var shortest = Duration.seconds(15)
        /// Without a pause until here, the chunk is cut at the quietest place of its last 5 seconds.
        public var longest = Duration.seconds(28)
        public var pause = Duration.milliseconds(500)

        public init() {}
    }

    private static let frame = PCM16kMono.sampleRate / 10
    /// Compared with the loudest moment so far. A pause is 20 dB quieter, and no speech at all 30 dB.
    private static let pauseRatio: Float = 0.1
    private static let quietRatio: Float = 0.03
    private static let searchedFrames = 50

    private let shortest: Int
    private let longest: Int
    private let pause: Int
    private var samples: [Float] = []
    /// The loudness of each complete tenth of a second in `samples`.
    private var frames: [Float] = []
    private var loudest: Float = 0
    private var cutSamples = 0

    public init(limits: Limits = .init()) {
        shortest = Int(limits.shortest / .milliseconds(100))
        longest = Int(limits.longest / .milliseconds(100))
        pause = Int(limits.pause / .milliseconds(100))
    }

    /// How much audio waits for the next cut.
    public var pendingSamples: Int { samples.count }

    /// That audio, exactly as `finish` would return it now. Looking at it changes nothing. Nil if there is none.
    public var waiting: SpeechChunk? {
        samples.isEmpty ? nil : front(samples: samples.count, frames: frames.count).chunk
    }

    /// Adds audio and returns the chunks it completes.
    public mutating func append(_ piece: [Float]) -> [SpeechChunk] {
        samples += piece
        var chunks: [SpeechChunk] = []
        while samples.count >= (frames.count + 1) * Self.frame {
            let start = frames.count * Self.frame
            frames.append(Self.loudness(of: samples[start..<start + Self.frame]))
            loudest = max(loudest, frames[frames.count - 1])
            if let count = framesToCut { chunks.append(cut(samples: count * Self.frame, frames: count)) }
        }
        return chunks
    }

    /// The rest, or nil if there is none.
    public mutating func finish() -> SpeechChunk? {
        samples.isEmpty ? nil : cut(samples: samples.count, frames: frames.count)
    }

    /// Another chunker that goes on from here with its own limits. It has the audio that waits here, and knows how loud
    /// the recording was so far. What it cuts changes nothing here.
    /// - Returns: also the chunks that are complete already.
    public func following(limits: Limits) -> (chunker: SpeechChunker, chunks: [SpeechChunk]) {
        var next = SpeechChunker(limits: limits)
        next.loudest = loudest
        next.cutSamples = cutSamples
        let chunks = next.append(samples)
        return (next, chunks)
    }

    private var framesToCut: Int? {
        if frames.count >= shortest, frames.suffix(pause).allSatisfy({ $0 < loudest * Self.pauseRatio }) {
            // In the middle of the pause, so that both sides keep some silence.
            return frames.count - pause / 2
        }
        guard frames.count >= longest else { return nil }
        let searched = frames.indices.suffix(min(Self.searchedFrames, frames.count - 1))
        return searched.min { frames[$0] < frames[$1] }
    }

    private mutating func cut(samples count: Int, frames frameCount: Int) -> SpeechChunk {
        let (chunk, level) = front(samples: count, frames: frameCount)
        loudest = max(loudest, level)
        samples.removeFirst(count)
        frames.removeFirst(frameCount)
        cutSamples += count
        return chunk
    }

    /// The first samples, and the loudness of their loudest tenth of a second.
    private func front(
        samples count: Int, frames frameCount: Int
    ) -> (chunk: SpeechChunk, level: Float) {
        // The last samples may not fill a frame. They count too.
        let level = max(
            frames.prefix(frameCount).max() ?? 0,
            Self.loudness(of: samples[min(frameCount * Self.frame, count)..<count]))
        let chunk = SpeechChunk(
            audio: PCM16kMono(samples: Array(samples.prefix(count))),
            start: PCM16kMono.duration(ofSamples: cutSamples),
            isQuiet: level < max(loudest, level) * Self.quietRatio)
        return (chunk, level)
    }

    private static func loudness(of samples: ArraySlice<Float>) -> Float {
        guard !samples.isEmpty else { return 0 }
        return (samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)).squareRoot()
    }
}
