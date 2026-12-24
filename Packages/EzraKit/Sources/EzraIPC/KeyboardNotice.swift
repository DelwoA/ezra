import Foundation

/// How long one dictation can last. The recorder and the keyboard's clock use the same numbers.
public enum DictationLimit {
    public static let duration: TimeInterval = 5 * 60
    /// From here on, the keyboard shows that the time is running out.
    public static let warning: TimeInterval = duration - 10
}

/// Which message stands above the keys, and for how long. One at a time, and never in the way of typing.
public struct KeyboardNotice: Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        /// The microphone button cannot start a dictation. The state says why.
        case explanation
        /// The dictation failed. The state says how.
        case failure
        /// The dictation reached `DictationLimit`, and its text was inserted.
        case limitReached
        /// The recording ended before the user stopped it, as with a call. What was said until then was inserted.
        case stoppedEarly
    }

    public static let duration: TimeInterval = 4

    public private(set) var reason: Reason?
    /// The keyboard has opened the app. The app can answer before the keyboard is gone, and the user reads the answer
    /// only after the way back.
    public private(set) var isWaitingForUser = false
    private var expiresAt = Date.distantPast
    private var lastState: DictationClient.State?
    private var recordingSince: Date?
    private var hasReachedLimit = false
    private var hasStoppedEarly = false

    public init() {}

    /// The text of a dictation went into the field. Call before `follow`.
    public mutating func inserted(wasCutOff: Bool) {
        hasStoppedEarly = wasCutOff
    }

    /// Call after every change of the dictation's state. Nil means that the keyboard cannot dictate at all.
    public mutating func follow(_ state: DictationClient.State?, now: Date) {
        defer { lastState = state }
        switch state {
        case .preparing, .stopped:
            startOver()
        case .recording(let since):
            startOver()
            recordingSince = since
        case .transcribing:
            reason = nil
            // Up to a second early, because the recording starts with what was heard just before the tap.
            if let recordingSince, now.timeIntervalSince(recordingSince) >= DictationLimit.duration - 1 {
                hasReachedLimit = true
            }
            // Transcribing takes time too, and that does not count.
            recordingSince = nil
        case .failed, .hostSilent:
            hasReachedLimit = false
            hasStoppedEarly = false
            if state != lastState { show(.failure, now: now) }
        case .ready, .sessionOff, .needsSetup, .resultWaiting, .soundWaiting, nil:
            // The user dealt with it, for example by typing.
            if reason == .failure { reason = nil }
            // Text that still waits is more important than the reason why it is short.
            if state == .ready || state == .sessionOff {
                // A call in the last second can look like both.
                if hasStoppedEarly {
                    show(.stoppedEarly, now: now)
                } else if hasReachedLimit {
                    show(.limitReached, now: now)
                }
            }
            hasReachedLimit = false
            hasStoppedEarly = false
            recordingSince = nil
        }
    }

    /// The microphone button cannot start a dictation now.
    public mutating func explain(now: Date) {
        isWaitingForUser = false
        show(.explanation, now: now)
    }

    /// The user moved on.
    public mutating func dismiss() {
        isWaitingForUser = false
        reason = nil
    }

    /// The keyboard opens the app. What arrives from now on waits.
    public mutating func leaveForApp() {
        isWaitingForUser = true
    }

    /// The keyboard is on screen again. A message that waited gets its full time.
    public mutating func comeBack(now: Date) {
        guard isWaitingForUser else { return }
        isWaitingForUser = false
        if let reason { show(reason, now: now) }
    }

    /// Returns the message whose time is up, if there is one.
    public mutating func expire(now: Date) -> Reason? {
        guard let reason, !isWaitingForUser, now >= expiresAt else { return nil }
        self.reason = nil
        return reason
    }

    private mutating func show(_ reason: Reason, now: Date) {
        self.reason = reason
        expiresAt = now.addingTimeInterval(Self.duration)
    }

    private mutating func startOver() {
        reason = nil
        recordingSince = nil
        hasReachedLimit = false
        hasStoppedEarly = false
    }
}
