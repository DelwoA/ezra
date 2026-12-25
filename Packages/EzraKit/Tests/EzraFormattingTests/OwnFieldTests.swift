import Testing

@testable import EzraFormatting

@Suite struct OwnFieldTests {
    private var field = OwnField()
    private var time = 0.0

    /// - Parameter keys: "⇧" is a tap on shift, "⌫" delete and " " the space bar.
    private mutating func type(_ keys: String) {
        for key in keys {
            time += 1
            switch key {
            case "⇧":
                field.press(.shift, at: time)
                field.liftShift(isTap: true)
            case "⌫": field.press(.delete, at: time)
            case " ": field.press(.space, at: time)
            default: field.press(.character(String(key)), at: time)
            }
        }
    }

    /// Catches a key that writes nothing, and two spaces that become a full stop.
    @Test mutating func theKeysWrite() {
        type("red  hea")
        #expect(field.text == "red  hea")
        type("⌫⌫")
        #expect(field.text == "red  h")
        field.empty()
        #expect(field.text.isEmpty)
    }

    /// Catches a key that leads somewhere else and leaves a trace in the text.
    @Test mutating func theOtherKeysWriteNothing() {
        type("a")
        for key in [Key.enter, .globe, .layer(.emoji), .layer(.numbers)] { field.press(key, at: 2) }
        #expect(field.text == "a")
    }

    /// Catches a search that starts with a capital, and a single shift that stays on.
    @Test mutating func shiftIsForOneLetter() {
        #expect(field.shift.mode == .off)
        type("⇧ab")
        #expect(field.text == "Ab")
        type("⇧ c")
        #expect(field.text == "Ab c")
        field.lockShift()
        type("de")
        #expect(field.text == "Ab cDE")
        field.startShiftOver()
        #expect(field.shift.mode == .off)
    }

    /// Catches delete in an empty field, and a held one that never says that it is done.
    @Test mutating func aHeldDeleteStopsAtTheStart() {
        type("⌫")
        #expect(field.text.isEmpty)
        type("ab")
        let deleted = (1...3).map { field.repeatDelete(tick: $0, at: 9) }
        #expect(deleted == [true, true, false])
        #expect(field.text.isEmpty)
    }

    /// Catches a held delete that never gets faster, and one that is felt although nothing goes.
    @Test mutating func aLongHoldTakesWords() {
        type("red heart")
        let deleted = (21...23).map { field.repeatDelete(tick: $0, at: 99) }
        #expect(deleted == [true, false, true])
        #expect(field.text.isEmpty)
    }

    /// Catches a swipe that takes one letter too many or a second word.
    @Test mutating func aSwipeTakesTheWord() {
        type("red heart⌫")
        field.deleteRestOfWord(at: 99)
        #expect(field.text == "red ")
        field.empty()
        type("⌫")
        field.deleteRestOfWord(at: 99)
        #expect(field.text.isEmpty)
    }

    /// Catches a text without an end.
    @Test mutating func theTextHasALimit() {
        type(String(repeating: "a", count: 100))
        #expect(field.text.count == OwnField.limit)
    }
}
