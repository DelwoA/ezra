import Foundation

/// The moment in which iOS replaces all that it knows about the field and its text.
///
/// iOS does that on a thread of its own, right after `textWillChange` and right before `textDidChange`. A keyboard that
/// asks for the field in between can crash. What waited for the main thread behind `textWillChange` runs exactly then.
public struct FieldArrival: Equatable, Sendable {
    /// iOS replaces the field as soon as `textWillChange` has returned, which takes far less than a millisecond. This is
    /// a fifth of a frame, so nobody sees it.
    static let duration: TimeInterval = 0.003

    private var start: TimeInterval?

    public init() {}

    /// - Parameter time: in seconds, from a clock that never goes back.
    public mutating func begin(at time: TimeInterval) {
        start = time
    }

    public mutating func end() {
        start = nil
    }

    /// How long a question about the field has to wait.
    public func rest(at time: TimeInterval) -> TimeInterval {
        guard let start else { return 0 }
        return max(0, start + Self.duration - time)
    }
}
