import CoreGraphics
import Foundation
import Testing

@testable import EzraFormatting

/// Named fingers on the real places of the keys. It keeps the steps, as the view would do them.
private struct Hands {
    var fingers = Fingers<String>()
    private(set) var steps: [FingerStep] = []
    private let slots: [KeyLayout.Slot]
    private var points: [String: CGPoint] = [:]

    init(isSplit: Bool = false) {
        slots = KeyLayout.qwerty(.letters, showsGlobe: false).slots(
            in: isSplit ? CGSize(width: 692, height: 162) : CGSize(width: 390, height: 216), isSplit: isSplit)
    }

    private func middle(of key: Key, isSecond: Bool = false) throws -> CGPoint {
        let slot = try #require(slots.first { $0.place == .init(key, isSecond: isSecond) })
        return CGPoint(x: slot.frame.midX, y: slot.frame.midY)
    }

    /// - Parameter offset: how far right of the middle.
    mutating func land(
        _ finger: String, on key: Key, offset: CGFloat = 0, chosenInRow: Key? = nil
    ) throws {
        var point = try middle(of: key)
        point.x += offset
        points[finger] = point
        steps += fingers.land(
            [.init(finger, on: .init(key), at: point, time: 0)], chosenInRow: chosenInRow)
    }

    /// Two or more in one event.
    mutating func landTogether(_ landings: [(finger: String, key: Key, time: TimeInterval)]) throws {
        steps += fingers.land(
            try landings.map {
                .init($0.finger, on: .init($0.key), at: try middle(of: $0.key), time: $0.time)
            })
    }

    mutating func slide(_ finger: String, to point: CGPoint) {
        points[finger] = point
        let place = slots.first { $0.touchFrame.contains(point) }?.place
        steps += fingers.move(finger, to: point, on: place)
    }

    mutating func slide(_ finger: String, to key: Key, isSecond: Bool = false) throws {
        slide(finger, to: try middle(of: key, isSecond: isSecond))
    }

    mutating func slide(_ finger: String, by x: CGFloat) throws {
        let point = try #require(points[finger])
        slide(finger, to: CGPoint(x: point.x + x, y: point.y))
    }

    mutating func lift(_ finger: String) { steps += fingers.lift(finger) }

    /// iOS takes the finger away.
    mutating func cancel(_ finger: String) { steps += fingers.cancel(finger) }

    /// A text goes in without a key.
    mutating func insertText() { steps += fingers.stopDeleting() }

    mutating func holdSpace() throws {
        let finger = try #require(fingers.typing?.finger)
        fingers.startTrackpad(at: try #require(points[finger]).x)
    }

    /// How the fingers on shift ended: true for a tap.
    var shiftLifts: [Bool] { steps.compactMap { if case .liftShift(let isTap) = $0 { isTap } else { nil } } }
    var typed: [Key] { steps.compactMap { if case .type(let key) = $0 { key } else { nil } } }
    var words: Int { steps.count { $0 == .deleteWord } }
    /// Whether the view's timer for a held delete key runs.
    var isTimerRunning: Bool { steps.last { $0 == .startDeleting || $0 == .stopDeleting } == .startDeleting }
    /// The key that the view waits for, so that it can be held.
    var waitsFor: FingerStep? { steps.last { if case .waitForHold = $0 { true } else { false } } }
}

private let (a, b, c, e) = (Key.character("a"), Key.character("b"), Key.character("c"), Key.character("e"))

@Suite struct FingersTests {
    /// Catches a letter of fast typing that is lost, typed twice, or typed after the next one.
    @Test func overlappingFingersTypeEachLetterOnceAndInOrder() throws {
        var hands = Hands()
        try hands.land("left", on: a)
        try hands.land("right", on: b)
        #expect(hands.typed == [a])
        hands.lift("left")
        try hands.land("left", on: c)
        hands.lift("left")
        hands.lift("right")
        #expect(hands.typed == [a, b, c])
    }

    /// Catches "teh": iOS reports two fingers in one event in no order, and their letters came as they liked.
    @Test(arguments: [false, true]) func twoFingersInOneEventTypeInTheOrderOfTheirTimes(isReversed: Bool)
        throws
    {
        var hands = Hands()
        try hands.land("left", on: c)
        let landings = [(finger: "right", key: a, time: 5.001), (finger: "left again", key: b, time: 5.004)]
        try hands.landTogether(isReversed ? landings.reversed() : landings)
        hands.lift("right")
        hands.lift("left again")
        #expect(hands.typed == [c, a, b])
        let felt = hands.steps.filter { if case .feel = $0 { true } else { false } }
        #expect(felt == [.feel(c), .feel(a), .feel(b)])
    }

    /// Catches a shift that waits until the finger lifts, so that the letter after it stays small.
    @Test func shiftActsWhenTheFingerLands() throws {
        var hands = Hands()
        try hands.land("left", on: .shift)
        try hands.land("right", on: b)
        hands.lift("left")
        hands.lift("right")
        #expect(hands.typed == [.shift, b])
    }

    /// Catches a slide that types both letters or the first one, and one that starts shift or delete.
    @Test func aSlideCorrectsALetterAndStartsNeitherShiftNorDelete() throws {
        var hands = Hands()
        try hands.land("left", on: a)
        try hands.slide("left", to: e)
        #expect(hands.steps.contains(.showPressed), "the finger has to see it")
        #expect(hands.waitsFor == .waitForHold(e, hasLanded: false))
        try hands.slide("left", to: .shift)
        try hands.slide("left", to: .delete)
        hands.lift("left")
        #expect(hands.typed == [e])
        #expect(!hands.isTimerRunning)
    }

    /// Catches a view that draws the letter above the finger again with every point, which stops it growing.
    @Test func aFingerThatMovesOnItsKeyChangesNothing() throws {
        var hands = Hands()
        try hands.land("left", on: a)
        let before = hands.steps
        try hands.slide("left", by: 3)
        #expect(hands.steps == before)
    }

    /// Catches a trackpad that starts under a finger that only corrected a miss, and one that never starts because the
    /// finger went from one space bar to the other.
    @Test func onlyAFingerThatLandedOnSpaceWaitsForTheTrackpad() throws {
        var hands = Hands(isSplit: true)
        try hands.land("left", on: b)
        try hands.slide("left", to: .space)
        #expect(hands.waitsFor == .waitForHold(.space, hasLanded: false))
        hands.lift("left")

        try hands.land("left", on: .space)
        try hands.slide("left", to: .space, isSecond: true)
        #expect(hands.fingers.typing?.place == .init(.space, isSecond: true), "this one is drawn as pressed")
        #expect(hands.waitsFor == .waitForHold(.space, hasLanded: true), "it waits on")
    }

    /// Catches a swipe that takes no word, more than one, or one when the finger only trembles or has already
    /// deleted letter by letter.
    @Test func aQuickSwipeOnDeleteTakesOneWord() throws {
        var hands = Hands()
        try hands.land("right", on: .delete, offset: -20)
        try hands.slide("right", by: -27)
        #expect(hands.words == 0)
        #expect(hands.isTimerRunning, "being on the letter beside delete is no reason to stop")
        try hands.slide("right", by: -2)
        #expect(hands.words == 1)
        #expect(!hands.isTimerRunning)
        try hands.slide("right", by: -40)
        hands.lift("right")
        #expect(hands.words == 1)
        #expect(hands.typed == [.delete])

        try hands.land("right", on: .delete)
        #expect(hands.fingers.repeatDelete() == 1)
        try hands.slide("right", by: -40)
        #expect(hands.words == 1)
        #expect(!hands.isTimerRunning, "the finger has left delete")
    }

    /// Catches a delete that goes on without a finger, and one that stops or counts wrongly under it: the count
    /// decides when whole words go.
    @Test func heldDeleteRepeatsUntilTheFingerLiftsOrLeaves() throws {
        var hands = Hands()
        try hands.land("right", on: .delete)
        #expect(hands.isTimerRunning)
        #expect((1...3).map { _ in hands.fingers.repeatDelete() } == [1, 2, 3])
        hands.lift("right")
        #expect(!hands.isTimerRunning)
        #expect(hands.fingers.repeatDelete() == nil)

        try hands.land("right", on: .delete)
        #expect(hands.fingers.repeatDelete() == 1, "each hold counts from the start")
        try hands.slide("right", by: 1)
        #expect(hands.isTimerRunning)
        try hands.slide("right", to: .enter)
        #expect(!hands.isTimerRunning)
    }

    /// Catches a drop on delete that eats the text while someone types, with any key and not only with letters, and one
    /// that takes a word when it runs off.
    @Test(arguments: [a, .space, .shift, .enter])
    func deleteStopsForGoodWhenAnotherFingerLands(key: Key) throws {
        var hands = Hands()
        try hands.land("drop", on: .delete)
        #expect(hands.fingers.repeatDelete() == 1)
        try hands.land("thumb", on: key)
        #expect(!hands.isTimerRunning)
        #expect(hands.fingers.repeatDelete() == nil)
        hands.lift("thumb")
        #expect(!hands.isTimerRunning)

        try hands.land("other drop", on: .delete)
        try hands.land("thumb", on: b)
        try hands.slide("other drop", by: -40)
        hands.lift("thumb")
        #expect(hands.words == 0)
        #expect(hands.typed == [.delete, key, .delete, b])
    }

    /// Catches a drop on delete that takes a dictation away again, right after "Insert" has put it into the field.
    @Test func deleteStopsForGoodWhenATextGoesIn() throws {
        var hands = Hands()
        try hands.land("drop", on: .delete)
        #expect(hands.fingers.repeatDelete() == 1)
        hands.insertText()
        #expect(!hands.isTimerRunning)
        #expect(hands.fingers.repeatDelete() == nil)
        try hands.slide("drop", by: -40)
        #expect(hands.words == 0)
    }

    /// Catches a drop on delete that keeps a real finger there from deleting on, when the drop goes away.
    @Test func theNewestFingerOnDeleteIsTheOneThatRepeats() throws {
        var hands = Hands()
        try hands.land("drop", on: .delete)
        #expect(hands.fingers.repeatDelete() == 1)
        try hands.land("thumb", on: .delete)
        #expect(hands.fingers.repeatDelete() == 1)
        hands.lift("drop")
        #expect(hands.isTimerRunning)
        #expect(hands.fingers.repeatDelete() == 2)
        hands.lift("thumb")
        #expect(!hands.isTimerRunning)
        #expect(hands.typed == [.delete, .delete])
    }

    /// Catches a space at the end of every cursor movement, and keys that stay dead after it.
    @Test func theTrackpadMovesTheCursorAndTypesNoSpace() throws {
        var hands = Hands()
        try hands.land("left", on: .space)
        try hands.holdSpace()
        #expect(hands.fingers.trackpad?.place == .init(.space))
        try hands.slide("left", by: -20)
        #expect(hands.steps.last == .moveCursor(-2))
        hands.lift("left")
        #expect(hands.steps.last == .endTrackpad)
        #expect(hands.typed == [])
        try hands.land("left", on: a)
        hands.lift("left")
        #expect(hands.typed == [a])
    }

    /// Catches a dead keyboard: a drop on the space bar makes it the trackpad, and then no key reacted any more.
    @Test func aRestingTrackpadEndsWhenAnotherFingerLands() throws {
        var hands = Hands()
        try hands.land("drop", on: .space)
        try hands.holdSpace()
        // A drop is never quite still.
        try hands.slide("drop", by: 8)
        try hands.land("thumb", on: a)
        #expect(hands.fingers.trackpad == nil)
        #expect(hands.steps.contains(.endTrackpad), "the letters must not stay pale")
        #expect(hands.steps.contains(.feel(a)))
        hands.lift("thumb")
        try hands.land("thumb", on: .space)
        try hands.slide("drop", by: 40)
        hands.lift("drop")
        hands.lift("thumb")
        #expect(hands.typed == [a, .space], "and the drop types and moves nothing")
        #expect(!hands.steps.contains { if case .moveCursor = $0 { true } else { false } })
    }

    /// Catches a cursor that stops under the finger because a second one touches the keys. The cursor can also be back
    /// where it began.
    @Test(arguments: [[-20], [-20, 20]] as [[CGFloat]])
    func aTrackpadThatMovedDoesNotEndWhenAnotherFingerLands(slides: [CGFloat]) throws {
        var hands = Hands()
        try hands.land("thumb", on: .space)
        try hands.holdSpace()
        for slide in slides { try hands.slide("thumb", by: slide) }
        try hands.land("other", on: a)
        try hands.slide("other", to: b)
        hands.lift("other")
        #expect(hands.fingers.trackpad != nil)
        #expect(!hands.steps.contains(.feel(a)))
        #expect(hands.typed == [])
        try hands.slide("thumb", by: -30)
        #expect(hands.steps.last == .moveCursor(-3))
    }

    /// Catches a letter that is lost because it was held a little too long, and one that comes twice: from its key
    /// and from the Row.
    @Test func theNextFingerTypesWhatWasChosenInTheRow() throws {
        var hands = Hands()
        try hands.land("left", on: e)
        hands.fingers.moveToRow()
        #expect(hands.fingers.rowFinger == "left")
        try hands.land("right", on: a, chosenInRow: .character("é"))
        #expect(hands.fingers.rowFinger == nil)
        hands.lift("left")
        hands.lift("right")
        #expect(hands.typed == [.character("é"), a])
    }

    /// Catches a Row that hears nothing when its finger lifts, and a key that types besides.
    @Test func aFingerThatLiftsInTheRowLeavesTheChoiceToIt() throws {
        var hands = Hands()
        try hands.land("left", on: e)
        hands.fingers.moveToRow()
        hands.lift("left")
        #expect(hands.steps.last == .letGoInRow)
        #expect(hands.typed == [])
        #expect(hands.fingers.rowFinger == nil)
    }

    /// Catches a letter that is lost because iOS took another finger away, such as a drop, and a drop that types when
    /// it goes.
    @Test func aFingerThatIOSTakesAwayKeepsTheLettersOfTheOthers() throws {
        var hands = Hands()
        try hands.land("drop", on: .shift)
        try hands.land("thumb", on: a)
        hands.cancel("drop")
        hands.lift("thumb")
        try hands.land("drop", on: c)
        hands.cancel("drop")
        hands.lift("drop")
        #expect(hands.typed == [.shift, a])
    }

    /// Catches a delete that goes on after iOS took its finger away, and one that stops because of another finger.
    @Test func onlyTheFingerOnDeleteStopsItWhenIOSTakesItAway() throws {
        var hands = Hands()
        try hands.land("drop", on: a)
        try hands.land("thumb", on: .delete)
        hands.cancel("drop")
        #expect(hands.isTimerRunning)
        hands.cancel("thumb")
        #expect(!hands.isTimerRunning)
        #expect(hands.fingers.repeatDelete() == nil)
    }

    /// Catches a cursor that stops under the finger, or a Row that closes, because iOS took another finger away, and
    /// one of the two that stays without its finger.
    @Test func theTrackpadAndTheRowEndOnlyWithTheirOwnFinger() throws {
        var hands = Hands()
        try hands.land("thumb", on: .space)
        try hands.holdSpace()
        try hands.slide("thumb", by: 20)
        try hands.land("drop", on: a)
        hands.cancel("drop")
        #expect(hands.fingers.trackpad != nil)
        hands.cancel("thumb")
        #expect(hands.fingers.trackpad == nil)
        #expect(hands.steps.last == .endTrackpad)

        try hands.land("drop", on: .shift)
        try hands.land("thumb", on: e)
        hands.fingers.moveToRow()
        hands.cancel("drop")
        #expect(hands.fingers.rowFinger == "thumb")
        hands.cancel("thumb")
        #expect(hands.fingers.rowFinger == nil)
        #expect(hands.steps.last == .closeRow)
        #expect(hands.typed == [.shift])
    }

    /// Catches a letter that is lost when the phone turns while its Row is open.
    @Test func whenTheRowHasToCloseItsFingerTypesOnAsOnAKey() throws {
        var hands = Hands()
        try hands.land("left", on: e)
        hands.fingers.moveToRow()
        hands.fingers.leaveRow(for: .character("é"), at: .zero)
        hands.lift("left")
        #expect(hands.typed == [.character("é")])
    }
}

/// Shift under one finger, while it or another one types.
@Suite struct HeldShiftTests {
    /// Runs the steps through shift, as the controller does. Returns the text.
    private func text(_ steps: [FingerStep]) -> String {
        var shift = ShiftState()
        var text = ""
        for step in steps {
            switch step {
            case .type(.shift): shift.press(at: 1)
            case .type(.character(let letter)): text += shift.type(letter)
            case .liftShift(let isTap): shift.lift(isTap: isTap)
            default: break
            }
        }
        return text
    }

    /// Catches a slide that types nothing, a small letter, or two capitals.
    @Test func aSlideFromShiftTypesOneCapital() throws {
        var hands = Hands()
        try hands.land("left", on: .shift)
        try hands.slide("left", to: a)
        #expect(hands.steps.contains(.showPressed), "the finger has to see it")
        #expect(hands.waitsFor == .waitForHold(a, hasLanded: false), "its accents are there too")
        try hands.slide("left", to: e)
        hands.lift("left")
        try hands.land("left", on: b)
        hands.lift("left")
        #expect(hands.typed == [.shift, e, b])
        #expect(text(hands.steps) == "Eb")
    }

    /// Catches a tap on shift that types Z or A, because the finger rolled over the edge.
    @Test func aTapThatRollsALittleTypesNothing() throws {
        var hands = Hands()
        try hands.land("left", on: .shift, offset: 26)
        try hands.slide("left", by: 8)
        hands.lift("left")
        #expect(hands.typed == [.shift])
        #expect(hands.shiftLifts == [true])
    }

    /// Catches a finger that thinks better of it and still types a letter.
    @Test func aSlideBackToShiftTypesNothing() throws {
        var hands = Hands()
        try hands.land("left", on: .shift)
        try hands.slide("left", to: a)
        try hands.slide("left", to: .shift)
        hands.lift("left")
        #expect(hands.typed == [.shift])
    }

    /// Catches only one capital while shift is held, and capitals that go on after it.
    @Test func whileShiftIsHeldAllLettersAreCapitals() throws {
        var hands = Hands()
        try hands.land("left", on: .shift)
        for key in [a, b, c] {
            try hands.land("right", on: key)
            hands.lift("right")
        }
        hands.lift("left")
        try hands.land("right", on: e)
        hands.lift("right")
        #expect(text(hands.steps) == "ABCe")
    }

    /// Catches capitals without end: shift under a finger that slid to a letter, when the next finger types that letter,
    /// when its Row types the accent, or when iOS takes the finger away.
    @Test func shiftEndsWithItsFinger() throws {
        var hands = Hands()
        try hands.land("left", on: .shift)
        try hands.slide("left", to: a)
        try hands.land("right", on: b)
        hands.lift("right")
        hands.lift("left")
        #expect(text(hands.steps) == "Ab")
        #expect(hands.shiftLifts == [false])

        hands = Hands()
        try hands.land("left", on: .shift)
        try hands.slide("left", to: e)
        hands.fingers.moveToRow()
        hands.lift("left")
        #expect(hands.steps.suffix(2) == [.letGoInRow, .liftShift(isTap: false)])

        for slides in [false, true] {
            hands = Hands()
            try hands.land("left", on: .shift)
            if slides { try hands.slide("left", to: a) }
            hands.cancel("left")
            #expect(hands.typed == [.shift])
            #expect(hands.shiftLifts == [false])
        }
    }
}
