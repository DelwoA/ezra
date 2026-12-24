import Synchronization
import Testing

@testable import EzraAudio

/// Time moves only when a test says so.
final class TestClock: Clock, Sendable {
    struct Instant: InstantProtocol {
        var offset = Duration.zero
        func advanced(by duration: Duration) -> Instant { Instant(offset: offset + duration) }
        func duration(to other: Instant) -> Duration { other.offset - offset }
        static func < (left: Instant, right: Instant) -> Bool { left.offset < right.offset }
    }

    private struct State {
        var now = Instant()
        var sleepers: [(deadline: Instant, continuation: CheckedContinuation<Void, Never>)] = []
    }

    private let state = Mutex(State())

    var now: Instant { state.withLock { $0.now } }
    var minimumResolution: Duration { .zero }

    /// Ignores cancellation until its time comes, like a timer that is already firing.
    func sleep(until deadline: Instant, tolerance: Duration?) async throws {
        await withCheckedContinuation { continuation in
            let isDue = state.withLock { state in
                if deadline <= state.now { return true }
                state.sleepers.append((deadline, continuation))
                return false
            }
            if isDue { continuation.resume() }
        }
    }

    /// Returns once somebody sleeps, so that the next `advance` wakes them. False if nobody does, so that a test fails
    /// and does not hang.
    func hasSleeper() async -> Bool {
        let end = ContinuousClock.now + .seconds(2)
        while state.withLock({ $0.sleepers.isEmpty }), ContinuousClock.now < end { await Task.yield() }
        return state.withLock { !$0.sleepers.isEmpty }
    }

    func advance(by duration: Duration) {
        let due = state.withLock { state in
            state.now = state.now.advanced(by: duration)
            let now = state.now
            defer { state.sleepers.removeAll { $0.deadline <= now } }
            return state.sleepers.filter { $0.deadline <= now }
        }
        for sleeper in due { sleeper.continuation.resume() }
    }
}

/// A microphone that the test speaks into.
final class TestMicrophone: AudioSource {
    private let state = Mutex<
        (stream: AsyncThrowingStream<[Float], any Error>.Continuation?, starts: Int, isRefused: Bool)
    >((nil, 0, false))

    var isOn: Bool { state.withLock { $0.stream != nil } }
    var starts: Int { state.withLock { $0.starts } }
    func refuse(_ isRefused: Bool) { state.withLock { $0.isRefused = isRefused } }

    func start() throws -> AsyncThrowingStream<[Float], any Error> {
        let (stream, continuation) = AsyncThrowingStream<[Float], any Error>.makeStream()
        try state.withLock {
            if $0.isRefused { throw AudioError.microphoneUnavailable }
            $0.stream = continuation
            $0.starts += 1
        }
        return stream
    }

    func stop() { end(nil) }
    func interrupt() { end(AudioError.interrupted) }
    func hear(_ samples: [Float]) { _ = state.withLock { $0.stream?.yield(samples) } }

    private func end(_ error: (any Error)?) {
        state.withLock {
            $0.stream?.finish(throwing: error)
            $0.stream = nil
        }
    }
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct WarmSessionTests {
    private typealias Session = WarmSession<TestClock>

    private let clock = TestClock()
    private let microphone = TestMicrophone()
    private let source: WarmSource
    private let session: Session
    private let events: AsyncStream<Session.Event>
    private let log = Log()

    private final class Log { var events: [Session.Event] = [] }

    init() {
        let (events, continuation) = AsyncStream.makeStream(of: Session.Event.self)
        self.events = events
        source = WarmSource(microphone)
        session = Session(clock: clock, source: source, timeout: .seconds(15 * 60)) { [log] in
            log.events.append($0)
            continuation.yield($0)
        }
    }

    private var ends: [Session.End] {
        log.events.compactMap { if case .ended(let end) = $0 { end } else { nil } }
    }

    /// Waits for the timer, which runs in its own task.
    private func nextEnd() async -> Session.End? {
        for await case .ended(let end) in events { return end }
        return nil
    }

    private func minutes(_ count: Double) { clock.advance(by: .seconds(count * 60)) }

    @Test func fifteenMinutesWithoutUseTurnTheMicrophoneOff() async throws {
        try session.start()
        #expect(microphone.isOn)
        #expect(log.events == [.changed(isInUse: false, remaining: .seconds(900))])
        clock.advance(by: .seconds(899))
        #expect(session.isActive)
        clock.advance(by: .seconds(1))
        #expect(!session.isActive, "true even before the timer has run")
        #expect(await nextEnd() == .expired)
        #expect(!microphone.isOn)
    }

    @Test func aUseExtendsTheSession() async throws {
        try session.start()
        minutes(14)
        try session.beginUse()
        minutes(2)
        session.endUse()
        #expect(log.events.last == .changed(isInUse: false, remaining: .seconds(900)))
        // The first timer is long due, and must not end the extended session.
        for _ in 0..<50 { await Task.yield() }
        minutes(14)
        #expect(session.isActive && microphone.isOn)
        #expect(ends.isEmpty)
        minutes(1)
        #expect(await nextEnd() == .expired)
        #expect(microphone.starts == 1, "one session, one microphone start")
    }

    // Bug: the session ends while the text of a long saved recording is written behind another app, and iOS pauses the
    // app. Or the work ends a recording, or turns a microphone on that the user has switched off.
    @Test func workOnASavedRecordingExtendsTheSession() throws {
        session.extend()
        #expect(!microphone.isOn && log.events.isEmpty)
        try session.start()
        minutes(14)
        session.extend()
        #expect(log.events.last == .changed(isInUse: false, remaining: .seconds(900)))
        try session.beginUse()
        session.extend()
        #expect(session.isInUse, "a new dictation has started meanwhile")
        session.endUse()
        minutes(15)
        session.extend()
        #expect(!session.isActive, "too late")
    }

    @Test func sixtyMinutesAlwaysEndIt() async throws {
        try session.start()
        for _ in 0..<5 {
            minutes(10)
            try session.beginUse()
            session.endUse()
        }
        #expect(log.events.last == .changed(isInUse: false, remaining: .seconds(600)), "not 15 minutes")
        minutes(10)
        #expect(await nextEnd() == .expired)
        #expect(!microphone.isOn)
    }

    @Test func aDictationThatRunsAtTheCapFinishesFirst() throws {
        session.timeout = .seconds(3_600)
        try session.start()
        minutes(59)
        try session.beginUse()
        minutes(4)
        #expect(session.isActive && microphone.isOn)
        session.endUse()
        #expect(ends == [.expired])
        #expect(!microphone.isOn)
    }

    @Test func aTranscriptionThatHangsCannotKeepTheMicrophoneOn() async throws {
        try session.beginUse()
        minutes(69)
        #expect(session.isActive)
        minutes(1)
        #expect(await nextEnd() == .expired)
        #expect(!microphone.isOn)
        session.endUse()
        #expect(ends == [.expired], "the late end of the use changes nothing")
    }

    @Test func offMeansThatTheMicrophoneStopsWithTheDictation() throws {
        session.timeout = .zero
        try session.beginUse()
        minutes(3)
        #expect(microphone.isOn)
        session.endUse()
        #expect(!microphone.isOn)
        #expect(ends == [.expired])
    }

    @Test func aNewTimeoutAppliesToTheRunningSession() throws {
        try session.start()
        minutes(6)
        session.timeout = .seconds(3_600)
        #expect(log.events.last == .changed(isInUse: false, remaining: .seconds(54 * 60)))
        session.timeout = .seconds(300)
        #expect(ends == [.expired], "the last use was 6 minutes ago")
        session.timeout = .seconds(900)
        #expect(!session.isActive, "a setting does not turn the microphone on")
    }

    @Test(arguments: [Session.End.stopped, .interrupted, .needsForeground])
    private func endingTurnsTheMicrophoneOffOnce(reason: Session.End) async throws {
        try session.start()
        session.end(reason)
        session.end(.stopped)
        #expect(!microphone.isOn && !session.isActive)
        #expect(ends == [reason])
        // The timer of the ended session must not end the next one.
        try session.start()
        minutes(14)
        for _ in 0..<50 { await Task.yield() }
        #expect(session.isActive)
        #expect(ends == [reason])
    }

    @Test func aRefusedMicrophoneStartsNoSession() throws {
        microphone.refuse(true)
        #expect(throws: AudioError.microphoneUnavailable) { try session.beginUse() }
        #expect(!session.isActive && !session.isInUse)
        #expect(log.events.isEmpty)
        microphone.refuse(false)
        try session.beginUse()
        #expect(session.isActive)
    }

    /// iOS paused the app, so the timer never ran. The next dictation needs a new session.
    @Test func aLateTimerDoesNotReviveAnOldSession() throws {
        try session.start()
        minutes(50)
        try session.beginUse()
        #expect(ends == [.expired])
        #expect(microphone.starts == 2)
        #expect(session.isInUse)
    }
}

@Suite(.timeLimit(.minutes(1))) struct WarmSourceTests {
    private let microphone = TestMicrophone()

    private func piece(_ value: Float, milliseconds: Int = 100) -> [Float] {
        Array(repeating: value, count: milliseconds * 16)
    }

    /// The pump runs in its own task. Waits for what it does.
    private func eventually(_ condition: () -> Bool) async {
        while !condition() { await Task.yield() }
    }

    @Test func outsideADictationOnlyTheLastMomentIsKept() async throws {
        let source = WarmSource(microphone)
        try source.open()
        for index in 1...100 { microphone.hear(piece(Float(index))) }
        await eventually { source.recentSamples.last == 100 }
        #expect(source.recentSamples == piece(97) + piece(98) + piece(99) + piece(100))
        #expect(!source.isCapturing)
        source.close()
        #expect(source.recentSamples.isEmpty, "nothing stays in memory after the session")
    }

    @Test func aDictationGetsTheMomentBeforeItAndNothingAfterIt() async throws {
        let source = WarmSource(microphone)
        try source.open()
        for index in 1...5 { microphone.hear(piece(Float(index))) }
        await eventually { source.recentSamples.last == 5 }
        let stream = try source.start()
        #expect(source.isCapturing && source.recentSamples.isEmpty)
        microphone.hear(piece(6))
        microphone.hear(piece(7))
        var heard: [Float] = []
        for try await samples in stream {
            heard += samples
            if heard.last == 7 { source.stop() }
        }
        #expect(heard == (2...7).flatMap { piece(Float($0)) })
        #expect(!source.isCapturing)
        #expect(source.isOpen && microphone.isOn, "the microphone stays on for the next dictation")

        microphone.hear(piece(8))
        await eventually { source.recentSamples.last == 8 }
        #expect(source.recentSamples == piece(8), "the earlier dictation does not leak into the next")
    }

    @Test func aDictationNeedsAnOpenMicrophone() {
        let source = WarmSource(microphone)
        #expect(throws: AudioError.microphoneUnavailable) { try source.start() }
        #expect(!microphone.isOn)
    }

    @Test func anInterruptionReachesTheDictationAndTheSession() async throws {
        let failures = Mutex(0)
        let source = WarmSource(microphone) { failures.withLock { $0 += 1 } }
        try source.open()
        let recorder = DictationRecorder(source: source)
        microphone.hear(piece(1))
        await #expect(throws: AudioError.interrupted) {
            try await recorder.record { _ in microphone.interrupt() }
        }
        await eventually { failures.withLock { $0 } == 1 }
        #expect(!source.isOpen && !source.isCapturing)
        // The user comes back and starts again.
        try source.open()
        #expect(source.isOpen && microphone.isOn)
    }

    @Test func closingKeepsWhatWasSaid() async throws {
        let failures = Mutex(0)
        let source = WarmSource(microphone) { failures.withLock { $0 += 1 } }
        try source.open()
        microphone.hear(piece(1))
        let samples = Mutex<[Float]>([])
        let recording = try await DictationRecorder(source: source).record { update in
            samples.withLock { $0 += update.samples }
            source.close()
        }
        #expect(recording.end == .stopped)
        #expect(samples.withLock { $0 }.isEmpty == false)
        #expect(!microphone.isOn)
        for _ in 0..<50 { await Task.yield() }
        #expect(failures.withLock { $0 } == 0, "a wanted end is not a failure")
    }
}
