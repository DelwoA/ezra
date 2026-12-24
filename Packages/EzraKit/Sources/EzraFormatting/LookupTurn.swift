import Foundation

/// Lets one lookup of words run at a time, and says when its result is out of date.
///
/// A key must never wait for a word. So a lookup starts a moment after the key, when the key has been drawn, and the
/// keys in between only leave a note here.
public struct LookupTurn: Equatable, Sendable {
    public enum Result: Equatable, Sendable {
        case show
        /// The text changed meanwhile. The result is dropped, and the lookup starts over.
        case startOver
    }

    /// Two frames. Shorter than the time between two keys, so the words still keep up with fast typing.
    public static let pause: TimeInterval = 0.035

    private var isRunning = false
    private var hasChanged = false

    public init() {}

    /// The text may have changed. Returns true if a lookup has to start, and false if the one that runs will see it.
    public mutating func textChanged() -> Bool {
        hasChanged = true
        guard !isRunning else { return false }
        isRunning = true
        return true
    }

    /// Call right before the text is read. Every later change makes the result out of date.
    public mutating func willRead() {
        hasChanged = false
    }

    /// The words are found.
    public mutating func finish() -> Result {
        guard !hasChanged else { return .startOver }
        isRunning = false
        return .show
    }
}

/// Bounds how long iOS's spelling checker may hold up the keys. It works on the main thread only, and how long it takes
/// depends on the iPhone and on the word.
public struct CheckerPace: Equatable, Sendable {
    /// A quarter of a frame. Nobody notices it.
    static let free: TimeInterval = 0.004
    /// After a longer answer, it rests for so many times as long. It can then never take more than a twentieth of the
    /// time.
    static let rest = 20.0

    private var restsUntil: TimeInterval = 0
    private var hasAnswered = false

    public init() {}

    /// How long it still rests.
    ///
    /// - Parameter time: in seconds, from a clock that never goes back.
    public func wait(at time: TimeInterval) -> TimeInterval { max(0, restsUntil - time) }

    public mutating func answered(from start: TimeInterval, to end: TimeInterval) {
        // For its first answer, iOS loads the dictionary. That happens once, and says nothing about the next one.
        defer { hasAnswered = true }
        guard hasAnswered, end - start > Self.free else { return }
        restsUntil = end + (end - start) * Self.rest
    }
}
