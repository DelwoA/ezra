import CoreGraphics
import Foundation
import Testing

@testable import EzraFormatting

@Suite struct SpaceCursorTests {
    private func moves(from start: CGFloat, to points: [CGFloat]) -> [Int] {
        var cursor = SpaceCursor(at: start)
        var moves: [Int] = []
        for point in points { moves.append(cursor.move(to: point)) }
        return moves
    }

    /// A finger is never quite still, and a fast one skips no characters.
    @Test func movesOneCharacterForEachStep() {
        #expect(moves(from: 100, to: [104, 109, 112, 136, 100, 82]) == [0, 1, 0, 3, -4, -2])
    }

    @Test func slowAndFastMovementsEndAtTheSamePlace() {
        let slow = moves(from: 0, to: Array(stride(from: 0, through: -100, by: -1)))
        #expect(slow.reduce(0, +) == moves(from: 0, to: [-100])[0])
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
