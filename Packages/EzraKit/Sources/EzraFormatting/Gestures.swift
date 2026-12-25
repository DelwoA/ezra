import CoreGraphics
import Foundation

/// The space bar as a trackpad: hold it, then slide to move the cursor. A quick finger takes it further.
public struct SpaceCursor: Equatable, Sendable {
    private struct Sample: Equatable, Sendable {
        let x: CGFloat
        let time: TimeInterval
    }

    public static let delay: TimeInterval = 0.3
    /// For a slow finger.
    static let pointsPerCharacter: CGFloat = 9
    /// How much further the cursor goes at how many points a second. With these, 80 points are as many characters as on
    /// Apple's keyboard: 12, 20, 27 and 34. Slower than the first, each character stays 9 points wide.
    private static let gains: [(speed: CGFloat, gain: CGFloat)] = [
        (75, 1), (150, 1.35), (400, 2.25), (1_000, 3.05), (2_000, 3.85),
    ]
    /// The speed is that of the last moment, because between two reports of iOS a finger that trembles looks quick.
    private static let moment: TimeInterval = 0.04

    /// Whether the cursor has moved at all. It may be back where it was.
    private(set) var hasMoved = false
    /// The last moment, oldest first.
    private var samples: [Sample]
    /// How far a slow finger would have come.
    private var distance: CGFloat = 0
    private var moved = 0

    /// - Parameters:
    ///   - x: where the finger is when the trackpad starts.
    ///   - time: in seconds, from a clock that never goes back.
    public init(at x: CGFloat, time: TimeInterval) {
        samples = [Sample(x: x, time: time)]
    }

    /// Returns by how many characters the cursor has to move now. Negative is to the left.
    public mutating func move(to x: CGFloat, at time: TimeInterval) -> Int {
        guard let last = samples.last else { return 0 }
        samples.removeAll { $0 != last && $0.time < time - Self.moment }
        let first = samples[0]
        let speed = time > first.time ? abs(x - first.x) / (time - first.time) : 0
        samples.append(Sample(x: x, time: time))
        distance += (x - last.x) * Self.gain(at: speed)
        // Many small steps add up to a little less than the whole, and the last character must not depend on that.
        let total = Int((distance / Self.pointsPerCharacter + (distance < 0 ? -0.001 : 0.001)))
        defer { moved = total }
        if total != moved { hasMoved = true }
        return total - moved
    }

    private static func gain(at speed: CGFloat) -> CGFloat {
        guard let next = gains.firstIndex(where: { speed < $0.speed }) else {
            return gains[gains.count - 1].gain
        }
        guard next > 0 else { return gains[0].gain }
        let (from, to) = (gains[next - 1], gains[next])
        return from.gain + (to.gain - from.gain) * (speed - from.speed) / (to.speed - from.speed)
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
