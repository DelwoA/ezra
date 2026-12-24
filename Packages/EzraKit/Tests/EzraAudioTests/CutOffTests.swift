import AVFAudio
import Foundation
import Synchronization
import Testing

@testable import EzraAudio

/// Recordings that end early: a call, a headset, a microphone that goes silent.
@Suite(.timeLimit(.minutes(1))) struct CutOffTests {
    private func sound(milliseconds: Int, from first: Int = 0) -> [Float] {
        (first..<first + milliseconds * 16).map { 0.2 + Float($0 % 1_000) / 10_000 }
    }

    /// Records until the source ends, and returns the sound too.
    private func record(from source: any AudioSource) async throws -> (samples: [Float], end: Recording.End) {
        let samples = Mutex<[Float]>([])
        let recording = try await DictationRecorder(source: source).record { update in
            samples.withLock { $0 += update.samples }
        }
        return (samples.withLock { $0 }, recording.end)
    }

    // Bug: a call after three seconds throws away what was said, although it is still in memory.
    @Test func aSourceThatFailsLeavesWhatWasSaid() async throws {
        let said = sound(milliseconds: 3_000)
        let recording = try await record(
            from: FixtureAudioSource(PCM16kMono(samples: said), failure: AudioError.interrupted))
        #expect(recording.end == .cutOff)
        #expect(recording.samples == said)
    }

    // Bug: a cut in the first moment gives an empty text instead of "interrupted", or one that comes a little later
    // throws the first word away. The session has 0.4 seconds from before the tap, which count.
    @Test(arguments: [(200, false), (299, false), (300, true), (400, true)])
    func aCutInTheFirstMomentStillFails(afterTheTap: Int, isKept: Bool) async throws {
        let microphone = TestMicrophone()
        let source = WarmSource(microphone)
        try source.open()
        microphone.hear(sound(milliseconds: 1_000))
        while source.recentSamples.isEmpty { await Task.yield() }

        let recorder = DictationRecorder(source: source)
        let samples = Mutex(0)
        let said = sound(milliseconds: afterTheTap)
        let work = Task {
            try await recorder.record { update in
                // The first piece is the moment before the tap.
                if samples.withLock({ $0 }) == 0 {
                    microphone.hear(said)
                    microphone.interrupt()
                }
                samples.withLock { $0 += update.samples.count }
            }
        }
        if isKept {
            #expect(try await work.value.end == .cutOff)
        } else {
            await #expect(throws: AudioError.interrupted) { try await work.value }
        }
        #expect(samples.withLock { $0 } == (400 + afterTheTap) * 16)
    }

    // Bug: X during a call still inserts the text.
    @Test func aCancelledRecordingIsNotCutOff() async throws {
        let microphone = TestMicrophone()
        let work = Task {
            try await DictationRecorder(source: microphone).record { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                microphone.interrupt()
            }
        }
        while !microphone.isOn { await Task.yield() }
        microphone.hear(sound(milliseconds: 1_000))
        await #expect(throws: CancellationError.self) { try await work.value }
    }

    // Bug: the bars dance over a microphone that hears nothing, or ten seconds of a muted headset end the dictation.
    @Test func zerosLeaveNoLoudnessAndEndNothing() async throws {
        let isLoud = Mutex<[Bool]>([])
        let sound = sound(milliseconds: 500)
        let zeros = [Float](repeating: 0, count: 10 * 16_000)
        let source = FixtureAudioSource(PCM16kMono(samples: sound + zeros + sound))
        let recording = try await DictationRecorder(source: source).record { update in
            isLoud.withLock { $0.append(update.level != nil) }
        }
        #expect(recording == Recording(duration: .seconds(11), end: .stopped))
        // In tenths of a second: sound, then zeros that could still be a pause, then a dead microphone, then sound.
        let expected = [(5 + 29, true), (71, false), (5, true)].flatMap {
            Array(repeating: $0.1, count: $0.0)
        }
        #expect(isLoud.withLock { $0 } == expected)
    }
}
