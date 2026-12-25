import CoreGraphics
import Foundation
import Testing

@testable import EzraFormatting

/// Named fingers on the real places of the keys. It keeps the steps, as the view would do them.
private struct Hands {
    var fingers: Fingers<String>
    private let field: FieldKind
    private(set) var steps: [FingerStep] = []
    private var points: [String: CGPoint] = [:]
    /// The keys that are on the screen. They follow the steps.
    private(set) var layer: KeyLayer?
    private var isSplit: Bool
    private var time: TimeInterval = 0

    /// - Parameter layer: nil for the row below the emoji.
    /// - Parameter field: it decides about the last row, and which keys come back.
    init(isSplit: Bool = false, layer: KeyLayer? = .letters, field: FieldKind = .text) {
        fingers = Fingers(home: field.home)
        self.field = field
        self.isSplit = isSplit
        self.layer = layer
    }

    private func slots(on layer: KeyLayer?) -> [KeyLayout.Slot] {
        KeyLayout.qwerty(layer ?? .emoji, showsGlobe: false, field: field).slots(
            in: isSplit ? CGSize(width: 692, height: 162) : CGSize(width: 390, height: 216), isSplit: isSplit)
    }

    /// - Parameter layer: where the key is. Nil for the keys on the screen.
    private func middle(of key: Key, isSecond: Bool = false, on layer: KeyLayer? = nil) throws -> CGPoint {
        let slot = try #require(
            slots(on: layer ?? self.layer).first { $0.place == .init(key, isSecond: isSecond) }, "\(key)")
        return CGPoint(x: slot.frame.midX, y: slot.frame.midY)
    }

    /// As the view and the controller do them.
    private mutating func perform(_ new: [FingerStep]) {
        steps += new
        for step in new where layer != nil {
            switch step {
            case .type(.layer(.emoji)): break
            case .type(.layer(let next)): layer = next
            case .type(let key) where key.leadsToLetters && layer != .letters: layer = field.home
            case .goBack(let back, _): layer = back
            default: break
            }
        }
    }

    /// - Parameters:
    ///   - offset: how far right of the middle.
    ///   - layer: the keys that the user has in mind, if others are on the screen.
    mutating func land(
        _ finger: String, on key: Key, offset: CGFloat = 0, chosenInRow: Key? = nil,
        aimedAt layer: KeyLayer? = nil
    ) throws {
        var point = try middle(of: key, on: layer)
        point.x += offset
        points[finger] = point
        land([.init(finger, at: point, time: 0)], chosenInRow: chosenInRow)
    }

    private mutating func land(_ landings: [Fingers<String>.Landing], chosenInRow: Key? = nil) {
        let all = Dictionary(
            uniqueKeysWithValues: [KeyLayer.letters, .numbers, .symbols].map { ($0, slots(on: $0)) })
        let current = slots(on: layer)
        perform(
            fingers.land(landings, chosenInRow: chosenInRow, on: layer) { point, layer in
                (layer.flatMap { all[$0] } ?? current).first { $0.touchFrame.contains(point) }?.place
            })
    }

    /// Two or more in one event.
    mutating func landTogether(
        _ landings: [(finger: String, key: Key, time: TimeInterval)], aimedAt layer: KeyLayer? = nil
    ) throws {
        land(try landings.map { .init($0.finger, at: try middle(of: $0.key, on: layer), time: $0.time) })
    }

    mutating func slide(_ finger: String, to point: CGPoint) {
        points[finger] = point
        let place = slots(on: layer).first { $0.touchFrame.contains(point) }?.place
        // Slow enough for the trackpad to stay exact.
        time += 10
        perform(fingers.move(finger, to: point, on: place, at: time))
    }

    mutating func slide(_ finger: String, to key: Key, isSecond: Bool = false) throws {
        slide(finger, to: try middle(of: key, isSecond: isSecond))
    }

    mutating func slide(_ finger: String, by x: CGFloat) throws {
        let point = try #require(points[finger])
        slide(finger, to: CGPoint(x: point.x + x, y: point.y))
    }

    mutating func lift(_ finger: String) { perform(fingers.lift(finger)) }

    /// iOS takes the finger away.
    mutating func cancel(_ finger: String) { perform(fingers.cancel(finger)) }

    /// A text goes in without a key.
    mutating func insertText() { steps += fingers.stopDeleting() }

    mutating func holdSpace() throws {
        let finger = try #require(fingers.typing?.finger)
        fingers.startTrackpad(at: try #require(points[finger]).x, time: time)
    }

    /// The key under the newest finger was held long enough.
    mutating func openRow() { perform(fingers.moveToRow()) }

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
private let (five, six, seven) = (Key.character("5"), Key.character("6"), Key.character("7"))
private let (numbers, symbols, letters) = (Key.layer(.numbers), Key.layer(.symbols), Key.layer(.letters))
private let apostrophe = Key.character("'")

/// Fingers on the keys of a field that is not for text.
@Suite struct FingersInOtherFieldsTests {
    /// Catches a field for numbers that loses them with each space: in fast typing, the next digit was then a letter.
    @Test func aSpaceKeepsTheNumbers() throws {
        var hands = Hands(layer: .numbers, field: .numbers)
        try hands.land("left", on: .space)
        try hands.land("right", on: five, aimedAt: .numbers)
        hands.lift("left")
        hands.lift("right")
        #expect(hands.typed == [.space, five])
        #expect(hands.layer == .numbers)
        // From #+=, 123 comes back.
        try hands.land("left", on: symbols)
        hands.lift("left")
        try hands.land("left", on: .space)
        hands.lift("left")
        #expect(hands.layer == .numbers)
    }

    /// Catches letters that go away again after ABC, and a slide from ABC or a held ABC that stays on them.
    @Test func theLettersAreThereAfterABC() throws {
        var hands = Hands(layer: .numbers, field: .numbers)
        try hands.land("left", on: letters)
        hands.lift("left")
        try hands.land("left", on: .space)
        try hands.land("right", on: a)
        hands.lift("right")
        #expect(hands.typed.suffix(2) == [.space, a])
        #expect(hands.layer == .letters)
        try hands.land("left", on: numbers)
        hands.lift("left")
        try hands.land("left", on: letters)
        try hands.slide("left", to: .space)
        hands.lift("left")
        #expect(hands.layer == .numbers)
        // Held, it lends its letters, also for a space.
        try hands.land("left", on: letters)
        try hands.land("right", on: .space)
        hands.lift("right")
        #expect(hands.layer == .letters)
        hands.lift("left")
        #expect(hands.layer == .numbers)
    }

    /// Catches a held full stop that types itself after the cursor has moved.
    @Test func inAnAddressTheFullStopIsATrackpad() throws {
        var hands = Hands(field: .address)
        try hands.land("left", on: .character("."))
        try hands.holdSpace()
        try hands.slide("left", by: 30)
        hands.lift("left")
        #expect(hands.steps.contains { if case .moveCursor = $0 { true } else { false } })
        #expect(hands.typed.isEmpty)
    }
}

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
        hands.openRow()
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
        hands.openRow()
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
        hands.openRow()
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
        hands.openRow()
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

    /// Catches a letter too many, because the thumb on shift rolls onto it while the other one still has to type.
    @Test func aThumbThatRollsOffShiftTypesNothingWhileAnotherFingerTypes() throws {
        var hands = Hands()
        try hands.land("left", on: .shift)
        try hands.land("right", on: b)
        try hands.slide("left", to: a)
        hands.lift("right")
        try hands.slide("left", by: 1)
        hands.lift("left")
        #expect(text(hands.steps) == "B")
        #expect(hands.shiftLifts == [true], "only its finger lifts, and shift has typed")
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
        hands.openRow()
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

/// 123, #+= and ABC change the keys when the finger lands.
@Suite struct LayerTests {
    /// Catches 123 that needs a slide or a hold now, and one that leads back after a tap.
    @Test func aTapStaysOnTheNumbers() throws {
        var hands = Hands()
        try hands.land("left", on: numbers)
        #expect(hands.layer == .numbers, "before the finger lifts")
        try hands.slide("left", by: 8)
        hands.lift("left")
        #expect(hands.layer == .numbers)
        try hands.land("right", on: five)
        hands.lift("right")
        #expect(hands.layer == .numbers)
        #expect(hands.typed == [numbers, five])
    }

    /// Catches the letter that a quick slide used to type, a symbol that is typed twice, and numbers that stay.
    @Test func aSlideTypesASymbolAndTheLettersComeBack() throws {
        var hands = Hands()
        try hands.land("left", on: numbers)
        try hands.slide("left", to: five)
        #expect(hands.waitsFor == .waitForHold(five, hasLanded: false))
        try hands.slide("left", to: six)
        hands.lift("left")
        #expect(hands.typed == [numbers, six])
        #expect(hands.layer == .letters)
        #expect(hands.steps.last == .goBack(to: .letters, isDone: true))
    }

    /// Catches keys that lead somewhere else than to where the finger came from.
    @Test(arguments: [
        (KeyLayer.numbers, symbols, Key.character("€"), KeyLayer.numbers), (.numbers, letters, a, .numbers),
        (.symbols, letters, a, .symbols), (.symbols, numbers, five, .symbols),
        // An apostrophe leads to the letters from everywhere.
        (.numbers, symbols, apostrophe, .letters),
    ])
    func theOtherTwoWorkTheSame(from layer: KeyLayer, key: Key, target: Key, back: KeyLayer) throws {
        var hands = Hands(layer: layer)
        try hands.land("left", on: key)
        try hands.slide("left", to: target)
        hands.lift("left")
        #expect(hands.typed == [key, target])
        #expect(hands.layer == back)
    }

    /// Catches a finger that cannot think better of it.
    @Test func aSlideBackTypesNothing() throws {
        var hands = Hands()
        try hands.land("left", on: numbers)
        try hands.slide("left", to: five)
        try hands.slide("left", to: letters)
        hands.lift("left")
        #expect(hands.typed == [numbers])
        #expect(hands.layer == .letters)
    }

    /// Catches a miss that can no longer be corrected: from 123 to the emoji beside it, and the other way round. The
    /// panel must not be closed again by the keys that come back.
    @Test func aSlideStillCorrectsAMiss() throws {
        var hands = Hands()
        try hands.land("left", on: numbers)
        try hands.slide("left", to: .layer(.emoji))
        hands.lift("left")
        #expect(hands.steps.last == .type(.layer(.emoji)))

        hands = Hands()
        try hands.land("left", on: .layer(.emoji))
        try hands.slide("left", to: numbers)
        hands.lift("left")
        #expect(hands.typed == [numbers])
        #expect(hands.layer == .numbers)
    }

    /// Catches letters in the place of symbols for the other thumb, and numbers that stay when 123 lifts.
    @Test func while123IsHeldTheOtherThumbTypesSymbols() throws {
        var hands = Hands()
        try hands.land("left", on: numbers)
        for key in [five, six] {
            try hands.land("right", on: key)
            hands.lift("right")
            #expect(hands.layer == .numbers)
        }
        hands.lift("left")
        #expect(hands.typed == [numbers, five, six])
        #expect(hands.layer == .letters)
    }

    /// Two quick thumbs. Catches numbers that go away after a tap on 123, because the next finger landed before it had
    /// lifted.
    @Test func aTapThatOverlapsTheNextOneIsATap() throws {
        var hands = Hands()
        try hands.land("left", on: numbers)
        try hands.land("right", on: five)
        hands.lift("left")
        hands.lift("right")
        try hands.land("right", on: six)
        hands.lift("right")
        #expect(hands.typed == [numbers, five, six])
        #expect(hands.layer == .numbers)
    }

    /// Catches a symbol that becomes the letter below it, because 123 lifts while another finger is still on the symbol
    /// and moves a little.
    @Test func theKeysNeverChangeUnderAFingerThatHasToType() throws {
        var hands = Hands()
        try hands.land("left", on: numbers)
        try hands.land("right", on: five)
        try hands.land("right 2", on: six)
        hands.lift("left")
        #expect(hands.layer == .numbers)
        try hands.slide("right 2", by: 2)
        hands.lift("right 2")
        #expect(hands.typed == [numbers, five, six])
        #expect(hands.layer == .letters)

        // Also if iOS takes that finger away, or if its Row decides.
        for ending in ["cancel", "row"] {
            hands = Hands()
            try hands.land("left", on: numbers)
            try hands.land("right", on: five)
            try hands.land("right 2", on: apostrophe)
            if ending == "row" { hands.openRow() }
            hands.lift("left")
            #expect(hands.layer == .numbers)
            if ending == "row" { hands.lift("right 2") } else { hands.cancel("right 2") }
            #expect(hands.layer == .letters, "\(ending)")
        }
    }

    /// Catches a "5" that becomes a "t": the thumb on 123 rolls onto a symbol and lifts, and the letters come back under
    /// the finger that still has to type.
    @Test func aThumbThatRollsOff123LeavesTheKeysToTheOtherFinger() throws {
        var hands = Hands()
        try hands.land("left", on: numbers)
        try hands.land("right", on: five)
        try hands.slide("left", to: .character("."))
        hands.lift("left")
        #expect(hands.layer == .numbers)
        try hands.slide("right", by: 2)
        hands.lift("right")
        #expect(hands.typed == [numbers, five])

        // The other finger may also lift first. A slide that is meant still works then.
        hands = Hands()
        try hands.land("left", on: numbers)
        try hands.land("right", on: five)
        try hands.slide("left", to: .character("."))
        hands.lift("right")
        try hands.slide("left", by: 1)
        #expect(hands.fingers.typing == nil)
        try hands.slide("left", to: six)
        hands.lift("left")
        #expect(hands.typed == [numbers, five, six])
    }

    /// Catches numbers that come back when #+= lifts, although a space has led to the letters meanwhile.
    @Test func afterASpaceTheLettersStayWhenTheHeldKeyLifts() throws {
        var hands = Hands(layer: .numbers)
        try hands.land("left", on: symbols)
        try hands.land("right", on: .space)
        hands.lift("right")
        #expect(hands.layer == .letters)
        hands.lift("left")
        #expect(hands.layer == .letters)
    }

    /// Catches ". 5" for ". t": the next letter lands before the last finger lifts, while the numbers are still on the
    /// screen.
    @Test(arguments: [Key.space, .enter, apostrophe])
    func theNextFingerMeansTheLettersThatComeBack(key: Key) throws {
        var hands = Hands(layer: .numbers)
        try hands.land("right", on: key)
        try hands.land("left", on: a, aimedAt: .letters)
        hands.lift("right")
        hands.lift("left")
        #expect(hands.typed == [key, a])

        // The same behind a slide from 123.
        hands = Hands()
        try hands.land("left", on: numbers)
        try hands.slide("left", to: five)
        try hands.land("right", on: e, aimedAt: .letters)
        hands.lift("left")
        hands.lift("right")
        #expect(hands.typed == [numbers, five, e])
        #expect(hands.layer == .letters)
    }

    /// Catches the letter before 123 that is lost or comes late.
    @Test func fastTypingKeepsItsOrderAcross123() throws {
        var hands = Hands()
        try hands.land("right", on: a)
        try hands.land("left", on: numbers)
        hands.lift("right")
        try hands.land("right", on: seven)
        hands.lift("left")
        hands.lift("right")
        #expect(hands.typed == [a, numbers, seven])
    }

    /// Catches two fingers in one event, of which the second is looked up on the keys from before 123.
    @Test func twoFingersInOneEventMeet123First() throws {
        var hands = Hands()
        // 123 is in the same place on every layer.
        try hands.landTogether(
            [(finger: "right", key: seven, time: 2), (finger: "left", key: letters, time: 1)],
            aimedAt: .numbers)
        hands.lift("right")
        #expect(hands.typed == [numbers, seven])
    }

    /// Catches a Row of 123 that no longer opens, one that opens behind numbers, and one after another finger has typed.
    @Test func aFingerThatRestsOn123StillGetsItsRow() throws {
        var hands = Hands()
        try hands.land("left", on: numbers)
        #expect(hands.fingers.holdable?.key == numbers)
        let steps = hands.steps
        let wait = try #require(steps.firstIndex(of: .waitForHold(numbers, hasLanded: true)))
        #expect(wait < (try #require(steps.firstIndex(of: .type(numbers)))), "only the letters have this Row")
        hands.openRow()
        #expect(hands.fingers.rowFinger == "left")
        #expect(hands.steps.last == .goBack(to: .letters, isDone: false), "and caps lock stays")
        hands.lift("left")
        #expect(hands.steps.last == .letGoInRow)

        hands = Hands()
        try hands.land("left", on: numbers)
        try hands.land("right", on: five)
        hands.lift("right")
        #expect(hands.fingers.holdable == nil)
    }

    /// Catches numbers that stay because iOS took the finger on 123 away.
    @Test func afterAFingerThatIOSTakesAwayTheLettersComeBack() throws {
        for slides in [false, true] {
            var hands = Hands()
            try hands.land("left", on: numbers)
            if slides { try hands.slide("left", to: five) }
            hands.cancel("left")
            #expect(hands.typed == [numbers])
            #expect(hands.layer == .letters)
        }
    }

    /// Catches a panel that closes under the finger. ABC there still waits until it lifts.
    @Test func belowAPanelABCWaitsForTheFinger() throws {
        var hands = Hands(layer: nil)
        try hands.land("left", on: letters)
        #expect(hands.typed == [])
        hands.lift("left")
        #expect(hands.typed == [letters])
    }
}
