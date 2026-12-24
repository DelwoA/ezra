import CoreGraphics
import Foundation
import Testing

@testable import EzraFormatting

@Suite struct SpaceCursorTests {
    /// - Parameter pause: between two reports of iOS.
    private func moves(from start: CGFloat, to points: [CGFloat], pause: TimeInterval) -> [Int] {
        var cursor = SpaceCursor(at: start, time: 0)
        var moves: [Int] = []
        for (index, point) in points.enumerated() {
            moves.append(cursor.move(to: point, at: TimeInterval(index + 1) * pause))
        }
        return moves
    }

    /// Slides at this speed, and rests for a moment first, as a finger does that has held the space bar.
    private func characters(_ distance: CGFloat, speed: CGFloat, reports: CGFloat = 60) -> Int {
        var cursor = SpaceCursor(at: 0, time: 0)
        let count = Int((distance.magnitude / speed * reports).rounded(.up))
        return (1...count).map { step in
            let part = CGFloat(step) / CGFloat(count)
            return cursor.move(to: distance * part, at: 0.3 + TimeInterval(part * distance.magnitude / speed))
        }.reduce(0, +)
    }

    /// Catches a slow finger that is less exact than before.
    @Test func aSlowFingerMovesOneCharacterForEachStep() {
        #expect(moves(from: 100, to: [104, 109, 112, 136, 100, 82], pause: 1) == [0, 1, 0, 3, -4, -2])
        #expect(
            moves(from: 0, to: Array(stride(from: -1, through: -90, by: -1)), pause: 0.02).reduce(0, +) == -10
        )
    }

    /// Catches a quick finger that comes no further, one that flies past the end, and a speed that depends on the
    /// direction or on how often the screen of this iPhone reports.
    @Test(arguments: [(50, 8...8), (150, 11...12), (400, 17...20), (1_000, 22...27), (2_000, 25...34)])
    func aQuickFingerGoesFurther(speed: CGFloat, expected: ClosedRange<Int>) {
        for reports in [60, 120] as [CGFloat] {
            let right = characters(80, speed: speed, reports: reports)
            #expect(expected.contains(right), "\(right) at \(speed), \(reports) Hz")
            #expect(characters(-80, speed: speed, reports: reports) == -right)
        }
    }

    /// Catches a cursor that runs away under a finger that only trembles.
    @Test func aFingerThatTremblesStaysWhereItIs() {
        let points = (0..<120).map { $0.isMultiple(of: 2) ? 101 : 99 } as [CGFloat]
        #expect(moves(from: 100, to: points, pause: 1 / 120).allSatisfy { $0 == 0 })
    }
}

@Suite struct DoubleSpaceTests {
    /// Each tap comes with its time and the text before the cursor.
    private func taps(_ taps: (TimeInterval, String?)...) -> [Bool] {
        var space = DoubleSpace()
        var results: [Bool] = []
        for (time, context) in taps { results.append(space.tap(at: time, before: context)) }
        return results
    }

    @Test(arguments: [
        ("word", true), ("3", true), ("(a)", true), ("Done.", false), ("a ", false), ("", false),
    ])
    func onlyAWordGetsAFullStop(context: String, expected: Bool) {
        #expect(taps((1, context), (1.3, context + " ")) == [false, expected])
    }

    @Test func nothingVisibleMeansNoFullStop() {
        #expect(taps((1, nil), (1.1, nil)) == [false, false])
    }

    @Test func slowTapsAreTwoSpaces() {
        #expect(taps((1, "word"), (1.4, "word ")) == [false, false])
    }

    @Test func aThirdTapIsASpace() {
        #expect(taps((1, "word"), (1.2, "word "), (1.4, "word. ")) == [false, true, false])
    }

    @Test func aKeyInBetweenStartsOver() {
        var space = DoubleSpace()
        _ = space.tap(at: 1, before: "word")
        space.reset()
        let isFullStop = space.tap(at: 1.2, before: "word ")
        #expect(!isFullStop)
    }
}

@Suite struct MicHoldTests {
    /// The user hears about each change once, and sliding to the right means nothing.
    @Test func slidingFarToTheLeftCancelsAndSlidingBackDoesNot() {
        var hold = MicHold()
        var seen: [Bool] = []
        for distance in [-60, -61, -200, -10, 100] as [CGFloat] {
            let changed = hold.move(by: distance)
            seen += [changed, hold.isCancelling]
        }
        #expect(seen == [false, false, true, true, false, true, true, false, false, false])
    }
}
