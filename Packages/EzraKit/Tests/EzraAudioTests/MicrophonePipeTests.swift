import AVFAudio
import Foundation
import Synchronization
import Testing

@testable import EzraAudio

/// The way from the audio thread to the reader, and who notices that the microphone has stopped.
@Suite(.timeLimit(.minutes(1))) struct MicrophonePipeTests {
    private let clock = TestClock()
    private let pipe: MicrophonePipe<TestClock>
    private let stream: AsyncThrowingStream<[Float], any Error>

    init() throws {
        let (stream, continuation) = AsyncThrowingStream<[Float], any Error>.makeStream()
        self.stream = stream
        pipe = MicrophonePipe(try SampleConverter(sampleRate: 16_000), continuation, clock: clock)
    }

    /// A tenth of a second, as the microphone delivers it.
    private func deliver(_ sample: Float = 0.2) throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1_600))
        buffer.frameLength = 1_600
        for index in 0..<1_600 { buffer.floatChannelData?[0][index] = sample }
        pipe.push(buffer)
    }

    /// Asks whether the microphone went silent.
    private final class Watch: Sendable {
        private let answer = Mutex<Bool?>(nil)

        init(_ pipe: MicrophonePipe<TestClock>) {
            Task { [self] in
                let isSilent = await pipe.waitForSilence()
                answer.withLock { $0 = isSilent }
            }
        }

        /// Nil if there is still none after a while. Then a test fails and does not hang.
        func answer(within limit: Duration = .seconds(2)) async -> Bool? {
            let end = ContinuousClock.now + limit
            while answer.withLock({ $0 == nil }), ContinuousClock.now < end { await Task.yield() }
            return answer.withLock { $0 }
        }

        func isWaiting() async -> Bool { await answer(within: .milliseconds(50)) == nil }
    }

    // Bug: a microphone that stops without a notice is never noticed, or a short gap ends a good dictation.
    @Test func threeSecondsWithoutABufferAreTheEnd() async throws {
        let watch = Watch(pipe)
        try #require(await clock.hasSleeper())
        clock.advance(by: .seconds(1))
        try deliver()
        // The first look, which was due three seconds after the start, must see the buffer.
        clock.advance(by: .milliseconds(2_900))
        try #require(await clock.hasSleeper())
        #expect(await watch.isWaiting(), "2.9 seconds after the last buffer")
        clock.advance(by: .milliseconds(100))
        #expect(await watch.answer() == true)
    }

    // Bug: a microphone that never delivers anything is waited for without end.
    @Test func noFirstBufferIsTheEndToo() async throws {
        // Starting the microphone can take long, for example with a headset.
        clock.advance(by: .seconds(10))
        let watch = Watch(pipe)
        try #require(await clock.hasSleeper())
        clock.advance(by: .milliseconds(2_900))
        #expect(await watch.isWaiting())
        clock.advance(by: .milliseconds(100))
        #expect(await watch.answer() == true)
    }

    // Bug: a slow iPhone reads the sound late, and that ends a good dictation.
    @Test func aBlockedReaderIsNotADeadMicrophone() async throws {
        let watch = Watch(pipe)
        try #require(await clock.hasSleeper())
        // Five seconds of sound that nobody reads.
        for _ in 0..<50 {
            clock.advance(by: .milliseconds(100))
            try deliver()
            try #require(await clock.hasSleeper())
        }
        #expect(await watch.isWaiting())

        pipe.close(with: .microphoneUnavailable)
        var count = 0
        await #expect(throws: AudioError.microphoneUnavailable) {
            for try await piece in stream { count += piece.count }
        }
        #expect(count == 50 * 1_600, "all that waited is read before the end")
    }

    // Bug: silence that the microphone does deliver, as from a muted headset, ends the dictation.
    @Test func tenSecondsOfZerosAreNotADeadMicrophone() async throws {
        let watch = Watch(pipe)
        try #require(await clock.hasSleeper())
        for _ in 0..<100 {
            clock.advance(by: .milliseconds(100))
            try deliver(0)
            try #require(await clock.hasSleeper())
        }
        #expect(await watch.isWaiting())
    }

    // Bug: the watch of a capture that ended reports a dead microphone, or never ends.
    @Test func aClosedPipeIsNotSilent() async throws {
        let watch = Watch(pipe)
        try #require(await clock.hasSleeper())
        pipe.close(with: nil)
        clock.advance(by: .seconds(3))
        #expect(await watch.answer() == false)
    }
}

/// What iOS says when it takes the microphone away.
@Suite(.timeLimit(.minutes(1))) struct InterruptionNoticesTests {
    private static let old = Notification.Name("test.interruption")
    private static let new = Notification.Name("test.did-become-inactive")

    private let center = NotificationCenter()

    private func notices(_ onInterruption: @escaping @Sendable () -> Void) -> InterruptionNotices {
        InterruptionNotices(
            [
                .init(name: Self.old) { $0.userInfo?["began"] as? Bool == true },
                .init(name: Self.new) { $0.userInfo?["system"] as? Bool == true },
            ], in: center, onInterruption: onInterruption)
    }

    // Bug: iOS 27 says it twice, in the new and in the old way, and one call gives two ends and two texts.
    @Test func twoNoticesOfOneEventAreOneEnd() async throws {
        let microphone = TestMicrophone()
        let ends = Mutex(0)
        let sessionEnds = Mutex(0)
        let notices = notices {
            ends.withLock { $0 += 1 }
            microphone.interrupt()
        }
        let source = WarmSource(microphone) { sessionEnds.withLock { $0 += 1 } }
        try source.open()
        let samples = Mutex(0)
        let work = Task { [center] in
            try await DictationRecorder(source: source).record { update in
                samples.withLock { $0 += update.samples.count }
                center.post(name: Self.new, object: nil, userInfo: ["system": true])
                center.post(name: Self.old, object: nil, userInfo: ["began": true])
            }
        }
        while !source.isCapturing { await Task.yield() }
        microphone.hear([Float](repeating: 0.2, count: 16_000))
        #expect(try await work.value.end == .cutOff)
        // The second report would come on another thread.
        try await Task.sleep(for: .milliseconds(50))
        #expect(ends.withLock { $0 } == 1 && sessionEnds.withLock { $0 } == 1)
        #expect(samples.withLock { $0 } == 16_000)
        #expect(!notices.stop(), "over already")
    }

    // Bug: turning the microphone off after a dictation, or the end of a call, ends the next recording.
    @Test func otherNoticesOfTheSameNameEndNothing() async throws {
        let ends = Mutex(0)
        let notices = notices { ends.withLock { $0 += 1 } }
        center.post(name: Self.new, object: nil, userInfo: ["system": false])
        center.post(name: Self.old, object: nil, userInfo: ["began": false])
        #expect(notices.stop(), "still waiting")
        // After the user stopped, a call is no interruption any more.
        center.post(name: Self.old, object: nil, userInfo: ["began": true])
        try await Task.sleep(for: .milliseconds(50))
        #expect(ends.withLock { $0 } == 0)
    }
}
