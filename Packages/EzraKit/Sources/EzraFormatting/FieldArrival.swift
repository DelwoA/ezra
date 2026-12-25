import Foundation

/// The moment in which iOS replaces all that it knows about the field and its text.
///
/// iOS does that on a thread of its own, right after `textWillChange` and right before `textDidChange`. A keyboard that
/// asks for the field in between can crash. What waited behind `textWillChange` runs exactly then, so everything that
/// can wait has to ask here first.
public struct FieldArrival: Equatable, Sendable {
    /// iOS needs less than a millisecond. If its second call never comes, the keyboard must not stay deaf.
    static let limit: TimeInterval = 0.1

    private var start: TimeInterval?

    public init() {}

    /// - Parameter time: in seconds, from a clock that never goes back.
    public mutating func begin(at time: TimeInterval) {
        start = time
    }

    public mutating func end() {
        start = nil
    }

    public func isUnderWay(at time: TimeInterval) -> Bool {
        guard let start else { return false }
        return time - start < Self.limit
    }
}
