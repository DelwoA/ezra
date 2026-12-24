import CoreGraphics
import Foundation

/// The space bar as a trackpad: hold it, then slide to move the cursor.
public struct SpaceCursor: Equatable, Sendable {
    public static let delay: TimeInterval = 0.3
    static let pointsPerCharacter: CGFloat = 9

    /// Whether the cursor has moved at all. It may be back where it was.
    private(set) var hasMoved = false
    private let start: CGFloat
    private var moved = 0

    /// - Parameter x: where the finger is when the trackpad starts.
    public init(at x: CGFloat) {
        start = x
    }

    /// Returns by how many characters the cursor has to move now. Negative is to the left.
    public mutating func move(to x: CGFloat) -> Int {
        let total = Int(((x - start) / Self.pointsPerCharacter).rounded(.towardZero))
        defer { moved = total }
        if total != moved { hasMoved = true }
        return total - moved
    }
}

/// Two quick taps on the space bar after a word type a full stop.
public struct DoubleSpace: Equatable, Sendable {
    static let interval: TimeInterval = 0.35

    private var lastTap: TimeInterval?

    public init() {}

    /// Returns true if the space that is already there has to become ". ".
    ///
    /// - Parameters:
    ///   - time: in seconds, from a clock that never goes back.
    ///   - context: the text before the cursor.
    public mutating func tap(at time: TimeInterval, before context: String?) -> Bool {
        let isQuick = lastTap.map { time - $0 <= Self.interval } ?? false
        lastTap = time
        guard isQuick, let context, context.last == " ", let end = context.dropLast().last,
            end.isLetter || end.isNumber || ["\"", "'", "”", "’", ")", "]"].contains(end)
        else { return false }
        lastTap = nil
        return true
    }

    /// Another key was pressed.
    public mutating func reset() {
        lastTap = nil
    }
}

/// Hold to talk: holding the microphone button records until the finger lifts, and sliding to the left first
/// throws the recording away.
public struct MicHold: Equatable, Sendable {
    public static let delay: TimeInterval = 0.35
    public static let cancelDistance: CGFloat = 60

    /// Lifting the finger now discards the recording.
    public private(set) var isCancelling = false

    public init() {}

    /// Returns true when `isCancelling` changed.
    ///
    /// - Parameter distance: from where the finger landed. Negative is to the left.
    public mutating func move(by distance: CGFloat) -> Bool {
        let wasCancelling = isCancelling
        isCancelling = distance < -Self.cancelDistance
        return isCancelling != wasCancelling
    }
}
