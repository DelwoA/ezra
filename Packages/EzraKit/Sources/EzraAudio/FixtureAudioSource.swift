import AVFAudio
import Foundation
import Synchronization

/// Plays prepared samples as if they came from the microphone.
public final class FixtureAudioSource: AudioSource {
    private static let chunk = PCM16kMono.sampleRate / 10

    private let samples: [Float]
    private let isRealTime: Bool
    private let failure: (any Error)?
    private let running = Mutex<Task<Void, Never>?>(nil)

    /// - Parameters:
    ///   - isRealTime: waits between pieces like a microphone. Otherwise all of them arrive at once.
    ///   - failure: thrown after the last sample. Without it, a real-time source goes on with silence.
    public init(_ audio: PCM16kMono, isRealTime: Bool = false, failure: (any Error)? = nil) {
        samples = audio.samples
        self.isRealTime = isRealTime
        self.failure = failure
    }

    /// Reads an audio file of any format that iOS can open.
    public static func samples(contentsOf url: URL) throws -> PCM16kMono {
        let file = try AVAudioFile(forReading: url)
        guard
            let buffer = AVAudioPCMBuffer(
                pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
        else { throw AudioError.unsupportedFormat }
        try file.read(into: buffer)
        let converter = try SampleConverter(sampleRate: file.processingFormat.sampleRate)
        return PCM16kMono(samples: try converter.convert(buffer) + converter.finish())
    }

    public func start() -> AsyncThrowingStream<[Float], any Error> {
        let (stream, continuation) = AsyncThrowingStream<[Float], any Error>.makeStream()
        let task = Task { [samples, isRealTime, failure] in
            var position = 0
            while !Task.isCancelled, position < samples.count || (isRealTime && failure == nil) {
                let end = min(position + Self.chunk, samples.count)
                let silence = isRealTime ? Self.chunk - max(end - position, 0) : 0
                let piece = position < end ? samples[position..<end] : []
                continuation.yield(piece + Array(repeating: 0, count: silence))
                position = max(end, position)
                if isRealTime { try? await Task.sleep(for: .milliseconds(100)) }
            }
            continuation.finish(throwing: Task.isCancelled ? nil : failure)
        }
        running.withLock { $0 = task }
        return stream
    }

    public func stop() {
        running.withLock { task in
            task?.cancel()
            task = nil
        }
    }
}
