/// When the engine for the taps of the keys has to start, and which tap waits for it. The engine itself is the
/// keyboard's.
///
/// A start ends some time after it was asked for. The keyboard can have gone and come back by then.
public struct TapEngineStarts: Sendable {
    public typealias Tap = KeyboardFeedback.Tap

    /// iOS can refuse the engine every time, for example without Full Access. A key must not pay for that, because all
    /// of it runs before its text goes in. One failure alone can be a stop that ended late.
    static let triesBeforePause = 2
    static let pause = Duration.seconds(10)

    private var latest = 0
    private var isUnderWay = false
    /// The last tap that found the engine asleep.
    private var missed: Tap?
    /// In a row.
    private var failures = 0
    private var lastFailure: ContinuousClock.Instant?

    public init() {}

    /// The keyboard has appeared. A start from before it went counts for nothing, because the engine was stopped since.
    ///
    /// - Returns: the number to give to `end`.
    public mutating func begin() -> Int {
        rest()
        failures = 0
        return next()
    }

    /// The keyboard has gone, and the engine is told to stop.
    public mutating func rest() {
        latest += 1
        isUnderWay = false
        missed = nil
    }

    /// Whether a key may ask the engine at all.
    public func letsTry(now: ContinuousClock.Instant) -> Bool {
        guard failures >= Self.triesBeforePause, let lastFailure else { return true }
        return now - lastFailure >= Self.pause
    }

    /// While a start is under way, a tap waits for its end. Otherwise it could come before the one that waits already.
    ///
    /// - Returns: whether the tap waits now.
    public mutating func holds(_ tap: Tap) -> Bool {
        guard isUnderWay else { return false }
        missed = tap
        return true
    }

    /// A tap found the engine asleep, and comes when the engine runs.
    ///
    /// - Returns: the number to give to `end`.
    public mutating func begin(for tap: Tap) -> Int {
        missed = tap
        return next()
    }

    /// - Returns: the tap to play now.
    public mutating func end(_ number: Int, runs: Bool, now: ContinuousClock.Instant) -> Tap? {
        guard number == latest else { return nil }
        isUnderWay = false
        defer { missed = nil }
        guard runs else {
            failed(now: now)
            return nil
        }
        return missed
    }

    /// A tap has played, or iOS says that its service is back.
    public mutating func recovered() {
        failures = 0
    }

    /// A start has failed, or the tap that waited for it could not be played either.
    public mutating func failed(now: ContinuousClock.Instant) {
        failures += 1
        lastFailure = now
    }

    private mutating func next() -> Int {
        latest += 1
        isUnderWay = true
        return latest
    }
}
