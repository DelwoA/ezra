import Testing

@testable import EzraFormatting

@Suite struct OwnFieldTests {
    private var field = OwnField()
    private var time = 0.0
    /// What a text field of iOS would hold.
    private var before = ""
    private var selected = ""
    private var after = ""

    private var text: String { before + selected + after }
    private var cursor: CursorContext {
        CursorContext(before: before, after: after, hasSelection: !selected.isEmpty, field: nil)
    }

    /// Does what the text field does, in UTF-16.
    private mutating func carryOut(_ edit: OwnField.Edit?) {
        guard let edit else { return }
        let distance = cursor.distance(passing: -edit.deletions)
        before = String(decoding: before.utf16.dropLast(-distance), as: UTF16.self) + edit.insertion
        selected = ""
    }

    private mutating func press(_ key: Key) {
        time += 1
        carryOut(field.press(key, at: cursor, time: time))
    }

    /// - Parameter keys: "⇧" is a tap on shift, "⌫" delete and " " the space bar.
    private mutating func type(_ keys: String) {
        for key in keys {
            switch key {
            case "⇧":
                press(.shift)
                field.liftShift(isTap: true)
            case "⌫": press(.delete)
            case " ": press(.space)
            default: press(.character(String(key)))
            }
        }
    }

    /// Whether something went on each tick.
    private mutating func holdDelete(_ ticks: ClosedRange<Int>) -> [Bool] {
        ticks.map { tick in
            let edit = field.repeatDelete(tick: tick, at: cursor, time: 99)
            carryOut(edit)
            return edit != nil
        }
    }

    /// Catches a key that writes nothing, and two spaces that become a full stop.
    @Test mutating func theKeysWrite() {
        type("red  hea")
        #expect(text == "red  hea")
        type("⌫⌫")
        #expect(text == "red  h")
    }

    /// Catches keys that write at the end instead of at the cursor, and a delete that takes what is to its right.
    @Test mutating func theKeysWriteAtTheCursor() {
        (before, after) = ("re", " heart")
        type("ed⌫")
        #expect(before == "ree")
        #expect(after == " heart")
    }

    /// Catches a selection that stays beside the new letter, and a delete that takes the letter before it too.
    @Test mutating func aSelectionGoesFirst() {
        (before, selected, after) = ("red ", "heart", "!")
        type("a")
        #expect(text == "red a!")
        (before, selected, after) = ("red ", "heart", "!")
        type("⌫")
        #expect(text == "red !")
        // The word before the selection was never meant.
        carryOut(field.deleteRestOfWord(at: cursor, time: 99))
        #expect(text == "red !")
    }

    /// Catches half an emoji, or a letter without its accent.
    @Test mutating func deleteTakesWholeCharacters() {
        for whole in ["👨‍👩‍👧‍👦", "🇱🇰", "👋🏽", "e\u{301}"] {
            (before, after) = ("a" + whole, "b")
            type("⌫")
            #expect(before == "a")
        }
    }

    /// Catches a key that leads somewhere else and leaves a trace in the text.
    @Test mutating func theOtherKeysWriteNothing() {
        type("a")
        for key in [Key.enter, .globe, .layer(.emoji), .layer(.numbers)] { press(key) }
        #expect(text == "a")
    }

    /// Catches a search that starts with a capital, and a single shift that stays on.
    @Test mutating func shiftIsForOneLetter() {
        #expect(field.shift.mode == .off)
        type("⇧ab")
        #expect(text == "Ab")
        type("⇧ c")
        #expect(text == "Ab c")
        field.lockShift()
        type("de")
        #expect(text == "Ab cDE")
        field.startShiftOver()
        #expect(field.shift.mode == .off)
    }

    /// Catches a single shift that is still on after Paste, and a caps lock that Paste ends.
    @Test mutating func aPasteEndsASingleShift() {
        type("⇧")
        field.textChanged(at: 9)
        #expect(field.shift.mode == .off)
        field.lockShift()
        field.textChanged(at: 10)
        #expect(field.shift.mode == .locked)
    }

    /// Catches delete in an empty field, and a held one that never says that it is done or goes on to the right of the
    /// cursor.
    @Test mutating func aHeldDeleteStopsAtTheStart() {
        type("⌫")
        #expect(text.isEmpty)
        (before, after) = ("ab", "cd")
        #expect(holdDelete(1...3) == [true, true, false])
        #expect(text == "cd")
    }

    /// Catches a held delete that never gets faster, and one that is felt although nothing goes.
    @Test mutating func aLongHoldTakesWords() {
        type("red heart")
        #expect(holdDelete(21...23) == [true, false, true])
        #expect(text.isEmpty)
    }

    /// Catches a swipe that takes one letter too many or a second word.
    @Test mutating func aSwipeTakesTheWord() {
        (before, after) = ("red heart", "s")
        type("⌫")
        carryOut(field.deleteRestOfWord(at: cursor, time: 99))
        #expect(text == "red s")
        (before, after) = ("", "")
        type("⌫")
        carryOut(field.deleteRestOfWord(at: cursor, time: 99))
        #expect(text.isEmpty)
    }

    /// Catches a text without an end, one that counts only what is before the cursor, and a full field in which nobody
    /// can replace a word.
    @Test mutating func theTextHasALimit() {
        (before, after) = (String(repeating: "a", count: 30), String(repeating: "b", count: 20))
        type(String(repeating: "c", count: 40))
        #expect(text.count == OwnField.limit)
        #expect(after.count == 20)
        selected = String(before.suffix(10))
        before.removeLast(10)
        type("d")
        #expect(text.count == OwnField.limit - 9)
    }

    /// Catches a paste that is longer than the field may be, or that brings line breaks along.
    @Test func aPasteFits() {
        let start = CursorContext(before: nil, after: nil, field: nil)
        #expect(OwnField.fitting("red\nheart\r\n", at: start) == "red heart")
        #expect(OwnField.fitting(String(repeating: "👋🏽", count: 99), at: start).count == OwnField.limit)
        let nearlyFull = CursorContext(
            before: String(repeating: "a", count: 40), after: String(repeating: "b", count: 17), field: nil)
        #expect(OwnField.fitting("heart", at: nearlyFull) == "hea")
    }

    /// Catches a cursor that stops inside an emoji, or that goes past the ends.
    @Test func theCursorPassesWholeCharacters() {
        let cursor = CursorContext(before: "a👋🏽", after: "🇱🇰b", field: nil)
        #expect(cursor.distance(passing: -1) == -4)
        #expect(cursor.distance(passing: -9) == -5)
        #expect(cursor.distance(passing: 1) == 4)
        #expect(cursor.distance(passing: 9) == 5)
        #expect(cursor.distance(passing: 0) == 0)
    }
}
