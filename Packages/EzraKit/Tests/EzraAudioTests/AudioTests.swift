import AVFAudio
import EzraAudio
import Foundation
import Synchronization
import Testing

/// A pure tone, as something with a known loudness and frequency.
private func tone(seconds: Double, sampleRate: Double, frequency: Double = 440, amplitude: Float = 0.5)
    -> [Float]
{
    (0..<Int(seconds * sampleRate)).map {
        amplitude * Float(sin(2 * .pi * frequency * Double($0) / sampleRate))
    }
}

private func buffer(channels: [[Float]], sampleRate: Double) throws -> AVAudioPCMBuffer {
    let format = try #require(
        AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: AVAudioChannelCount(channels.count))
    )
    let count = channels[0].count
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)))
    for (index, samples) in channels.enumerated() {
        buffer.floatChannelData![index].update(from: samples, count: count)
    }
    buffer.frameLength = AVAudioFrameCount(count)
    return buffer
}

@Suite struct PCM16kMonoTests {
    @Test func durationFollowsTheSampleRate() {
        #expect(PCM16kMono(samples: Array(repeating: 0, count: 24_000)).duration == .milliseconds(1_500))
        #expect(PCM16kMono(samples: []).duration == .zero)
    }
}

@Suite struct SampleConverterTests {
    /// 48 kHz is the built-in microphone, 44.1 kHz some headsets, and 16 kHz needs no change.
    @Test(arguments: [48_000.0, 44_100, 24_000, 16_000])
    func keepsLengthPitchAndLoudness(sampleRate: Double) throws {
        let converter = try SampleConverter(sampleRate: sampleRate)
        let samples = tone(seconds: 1, sampleRate: sampleRate)
        var output: [Float] = []
        // In uneven pieces, as from a microphone. A converter that lost its state would click at each seam.
        for start in stride(from: 0, to: samples.count, by: 4_097) {
            output += try converter.convert(Array(samples[start..<min(start + 4_097, samples.count)]))
        }
        output += try converter.finish()
        #expect(abs(output.count - 16_000) <= 32)

        let middle = output[2_000..<14_000]
        let crossings = zip(middle, middle.dropFirst()).count { $0 < 0 && $1 >= 0 }
        #expect(abs(crossings - 330) <= 1, "440 Hz crosses zero upwards 330 times in 0.75 seconds")
        #expect(abs((middle.max() ?? 0) - 0.5) < 0.02)
    }

    @Test func mixesTheChannels() throws {
        let left = tone(seconds: 0.5, sampleRate: 16_000)
        let converter = try SampleConverter(sampleRate: 16_000)
        let opposite = try buffer(channels: [left, left.map { -$0 }], sampleRate: 16_000)
        #expect(try converter.convert(opposite).allSatisfy { abs($0) < 0.001 })
    }

    @Test func refusesWhatItCannotConvert() throws {
        #expect(throws: AudioError.unsupportedFormat) { try SampleConverter(sampleRate: 0) }
        // The format changed under a running recording.
        let converter = try SampleConverter(sampleRate: 48_000)
        let other = try buffer(channels: [[0, 0]], sampleRate: 16_000)
        #expect(throws: AudioError.unsupportedFormat) { try converter.convert(other) }
    }
}

@Suite struct AudioLevelTests {
    @Test func followsLoudness() {
        let quiet = AudioLevel.level(of: tone(seconds: 0.1, sampleRate: 16_000, amplitude: 0.02))
        let loud = AudioLevel.level(of: tone(seconds: 0.1, sampleRate: 16_000, amplitude: 0.8))
        #expect(0 < quiet && quiet < loud && loud <= 1)
    }

    @Test func staysInRange() {
        #expect(AudioLevel.level(of: [Float]()) == 0)
        #expect(AudioLevel.level(of: [Float](repeating: 0, count: 100)) == 0)
        #expect(AudioLevel.level(of: [Float](repeating: 0.000_1, count: 100)) == 0)
        #expect(AudioLevel.level(of: [Float](repeating: 3, count: 100)) == 1, "clipping input")
    }
}

extension DictationRecorder {
    /// Records and keeps the audio, which the recorder itself does not.
    fileprivate func collect(
        onUpdate: @Sendable (RecordingUpdate) -> Void = { _ in }
    ) async throws -> (audio: PCM16kMono, end: Recording.End) {
        let samples = Mutex<[Float]>([])
        let recording = try await record { update in
            samples.withLock { $0 += update.samples }
            onUpdate(update)
        }
        let audio = PCM16kMono(samples: samples.withLock { $0 })
        #expect(recording.duration == audio.duration)
        return (audio, recording.end)
    }
}

@Suite(.timeLimit(.minutes(1))) struct DictationRecorderTests {
    private struct SourceBroke: Error {}

    /// Counts how often it is started and stopped.
    private final class SpySource: AudioSource {
        let base: FixtureAudioSource
        let stops = Mutex(0)
        init(_ base: FixtureAudioSource) { self.base = base }
        func start() -> AsyncThrowingStream<[Float], any Error> { base.start() }
        func stop() {
            stops.withLock { $0 += 1 }
            base.stop()
        }
    }

    private let second = PCM16kMono(samples: tone(seconds: 1, sampleRate: 16_000))

    @Test func collectsEverySampleAndReportsProgress() async throws {
        let updates = Mutex<[RecordingUpdate]>([])
        let recording = try await DictationRecorder(source: FixtureAudioSource(second)).collect { update in
            updates.withLock { $0.append(update) }
        }
        #expect(recording.audio == second)
        #expect(recording.end == .stopped)
        updates.withLock {
            #expect($0.map(\.duration) == (1...10).map { .milliseconds($0 * 100) })
            #expect($0.allSatisfy { ($0.level ?? 0) > 0.5 })
        }
    }

    @Test func theLimitCutsTheAudioExactly() async throws {
        let source = SpySource(FixtureAudioSource(second, isRealTime: true))
        // Not a multiple of the source's pieces.
        let recorder = DictationRecorder(source: source, maximumDuration: .milliseconds(250))
        let recording = try await recorder.collect()
        #expect(recording.end == .limit)
        #expect(recording.audio.samples == Array(second.samples.prefix(4_000)))
        #expect(source.stops.withLock { $0 } > 0, "the microphone must not stay on")
    }

    @Test func aDictationLastsAtMostFiveMinutes() async throws {
        #expect(DictationRecorder.maximumDuration == .seconds(300))
        let long = PCM16kMono(samples: Array(repeating: 0.1, count: 301 * 16_000))
        let recording = try await DictationRecorder(source: FixtureAudioSource(long)).collect()
        #expect(recording.end == .limit)
        #expect(recording.audio.duration == .seconds(300))
    }

    @Test func stopKeepsTheAudioSoFar() async throws {
        let recorder = DictationRecorder(source: FixtureAudioSource(second, isRealTime: true))
        let recording = try await recorder.collect { _ in recorder.stop() }
        #expect(recording.end == .stopped)
        #expect(!recording.audio.samples.isEmpty)
        #expect(recording.audio.samples.count < second.samples.count)
    }

    @Test func aFailureStopsTheSource() async throws {
        let short = PCM16kMono(samples: Array(second.samples.prefix(8_000)))
        let source = SpySource(FixtureAudioSource(short, failure: AudioError.interrupted))
        await #expect(throws: AudioError.interrupted) {
            try await DictationRecorder(source: source).collect()
        }
        #expect(source.stops.withLock { $0 } > 0)
    }

    @Test func cancellationDiscardsTheAudio() async throws {
        let source = SpySource(FixtureAudioSource(second, isRealTime: true))
        let work = Task { try await DictationRecorder(source: source).collect() }
        try await Task.sleep(for: .milliseconds(150))
        work.cancel()
        await #expect(throws: CancellationError.self) { try await work.value }
        #expect(source.stops.withLock { $0 } > 0)
    }

    @Test func aSourceCanRecordAgain() async throws {
        let recorder = DictationRecorder(source: FixtureAudioSource(second))
        #expect(try await recorder.collect().audio == second)
        #expect(try await recorder.collect().audio == second)
    }

    @Test func readsAnAudioFile() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).caf")
        defer { try? FileManager.default.removeItem(at: url) }
        let samples = tone(seconds: 1, sampleRate: 44_100)
        // In a function, because the file is complete only once the writer is gone.
        func write() throws {
            let buffer = try buffer(channels: [samples, samples], sampleRate: 44_100)
            try AVAudioFile(forWriting: url, settings: buffer.format.settings).write(from: buffer)
        }
        try write()
        let audio = try FixtureAudioSource.samples(contentsOf: url)
        #expect(abs(audio.samples.count - 16_000) <= 32)
    }
}
