/// When a session has to end. A use is the start or the end of a dictation.
public struct SessionPolicy<Instant: InstantProtocol>: Sendable where Instant.Duration == Duration {
    /// A session never lasts longer, however much it is used.
    public static var maximumDuration: Duration { .seconds(60 * 60) }
    /// A dictation that runs at the maximum may finish, but a transcription that hangs must not keep the
    /// microphone on for good.
    public static var longestOverrun: Duration { .seconds(10 * 60) }

    public let startedAt: Instant
    /// How long the microphone stays on without use. Zero ends the session with the dictation.
    public var timeout: Duration
    public private(set) var lastUseAt: Instant
    public private(set) var isInUse = false

    public init(startedAt: Instant, timeout: Duration) {
        self.startedAt = startedAt
        self.timeout = timeout
        lastUseAt = startedAt
    }

    /// When the microphone turns off if nothing else happens.
    public var endsAt: Instant {
        let cap = startedAt.advanced(by: Self.maximumDuration)
        return isInUse
            ? cap.advanced(by: Self.longestOverrun) : min(lastUseAt.advanced(by: timeout), cap)
    }

    public mutating func beginUse(at now: Instant) {
        isInUse = true
        lastUseAt = now
    }

    public mutating func endUse(at now: Instant) {
        isInUse = false
        lastUseAt = now
    }
}

/// The time during which the microphone stays on and the keyboard can dictate without opening the app.
///
/// Turns the microphone on and off, and decides when. The clock is injected so that tests need no waiting.
@MainActor
public final class WarmSession<SessionClock: Clock> where SessionClock.Duration == Duration {
    public enum End: Equatable, Sendable {
        case expired
        /// The user stopped it, in the app or in the Live Activity.
        case stopped
        /// A call, another app or a change of the microphone.
        case interrupted
        /// iOS refused to transcribe in the background, so the app has to come to the front.
        case needsForeground
    }

    public enum Event: Equatable, Sendable {
        /// The session started, or was used. `remaining` is the time until it ends without another use.
        case changed(isInUse: Bool, remaining: Duration)
        case ended(End)
    }

    private let clock: SessionClock
    private let source: WarmSource
    private let onEvent: (Event) -> Void
    private var policy: SessionPolicy<SessionClock.Instant>?
    private var timer: Task<Void, Never>?

    /// How long the microphone stays on without use. A change also applies to a running session.
    public var timeout: Duration {
        didSet {
            guard timeout != oldValue, policy != nil else { return }
            policy?.timeout = timeout
            update()
        }
    }

    public init(
        clock: SessionClock, source: WarmSource, timeout: Duration, onEvent: @escaping (Event) -> Void
    ) {
        self.clock = clock
        self.source = source
        self.timeout = timeout
        self.onEvent = onEvent
    }

    /// Asks the clock too, because a timer can be late when iOS has paused the app.
    public var isActive: Bool {
        guard let policy else { return false }
        return clock.now < policy.endsAt && source.isOpen
    }

    public var isInUse: Bool { policy?.isInUse ?? false }

    /// Turns the microphone on without a dictation. iOS allows that only while the app is on screen.
    public func start() throws {
        try open()
        update()
    }

    /// A dictation starts. It starts a session if there is none.
    public func beginUse() throws {
        try open()
        policy?.beginUse(at: clock.now)
        update()
    }

    /// The dictation has its text, failed or was cancelled. Until then the microphone stays on, because
    /// without it iOS could pause the app in the middle of the transcription.
    public func endUse() {
        guard isInUse else { return }
        policy?.endUse(at: clock.now)
        update()
    }

    /// The app works on the text of a saved recording, and nobody is recording. The time without use starts again,
    /// because iOS would pause an app that has left the screen and has no microphone.
    public func extend() {
        guard isActive, !isInUse else { return }
        policy?.endUse(at: clock.now)
        update()
    }

    /// Turns the microphone off at once. A recording that is running keeps what it has.
    public func end(_ reason: End) {
        guard policy != nil else { return }
        policy = nil
        timer?.cancel()
        timer = nil
        source.close()
        onEvent(.ended(reason))
    }

    private func open() throws {
        // The time may be up although the timer has not run yet.
        if policy != nil, !isActive { end(source.isOpen ? .expired : .interrupted) }
        guard policy == nil else { return }
        try source.open()
        policy = SessionPolicy(startedAt: clock.now, timeout: timeout)
    }

    private func update() {
        timer?.cancel()
        guard let policy else { return }
        let now = clock.now
        let endsAt = policy.endsAt
        guard now < endsAt else { return end(.expired) }
        timer = Task { [weak self, clock] in
            try? await clock.sleep(until: endsAt, tolerance: nil)
            guard !Task.isCancelled else { return }
            self?.end(.expired)
        }
        onEvent(.changed(isInUse: policy.isInUse, remaining: now.duration(to: endsAt)))
    }
}
