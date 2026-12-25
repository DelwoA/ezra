import CoreGraphics
import Foundation
import Testing

@testable import EzraFormatting

@Suite struct KeyLayoutTests {
    private static let layers: [KeyLayer] = [.letters, .numbers, .symbols]
    /// A small and a large iPhone, upright and on its side.
    private static let sizes = [
        CGSize(width: 320, height: 216), CGSize(width: 440, height: 216), CGSize(width: 956, height: 162),
    ]

    private static var layouts: [KeyLayout] {
        layers.flatMap { [.qwerty($0, showsGlobe: true), .qwerty($0, showsGlobe: false)] }
    }

    @Test func everyASCIICharacterCanBeTyped() {
        var typed: Set<Character> = [" "]
        for layer in Self.layers {
            for case .character(let text) in KeyLayout.qwerty(layer, showsGlobe: false).keys {
                typed.formUnion(text)
                typed.formUnion(text.uppercased())
            }
        }
        let printable = Set((32..<127).map { Character(UnicodeScalar($0)) })
        // For the backtick, the apostrophe has to be held.
        #expect(printable.subtracting(typed) == ["`"])
    }

    @Test(arguments: layers)
    func everyLayerCanBeLeft(layer: KeyLayer) {
        let keys = KeyLayout.qwerty(layer, showsGlobe: false).keys
        #expect(keys.contains { if case .layer(let other) = $0 { other != layer } else { false } })
        for key in [Key.delete, .space, .enter] { #expect(keys.contains(key)) }
        #expect(keys.contains(.shift) == (layer == .letters))
    }

    @Test func theGlobeIsThereOnlyWhenIOSNeedsIt() {
        for layer in Self.layers {
            #expect(KeyLayout.qwerty(layer, showsGlobe: true).keys.contains(.globe))
            #expect(!KeyLayout.qwerty(layer, showsGlobe: false).keys.contains(.globe))
        }
    }

    @Test(arguments: sizes)
    func everyPointBelongsToOneKey(size: CGSize) {
        for layout in Self.layouts {
            let slots = layout.slots(in: size)
            #expect(slots.count == layout.keys.count)
            for x in stride(from: 1.3, to: size.width, by: 7.1) {
                for y in stride(from: 1.3, to: size.height, by: 7.1) {
                    let hits = slots.filter { $0.touchFrame.contains(CGPoint(x: x, y: y)) }
                    #expect(hits.count == 1, "\(hits.map(\.key)) at \(x), \(y)")
                }
            }
        }
    }

    /// Shift and delete are drawn apart from the letters, but there is no dead gap between them.
    @Test func theThirdRowHasGapsThatStillReact() throws {
        let slots = KeyLayout.qwerty(.letters, showsGlobe: false)
            .slots(in: CGSize(width: 393, height: 220), margin: 3)
        let shift = try #require(slots.first { $0.key == .shift })
        let z = try #require(slots.first { $0.key == .character("z") })
        let delete = try #require(slots.first { $0.key == .delete })
        #expect(z.frame.minX - shift.frame.maxX > 10)
        #expect(abs(shift.touchFrame.maxX - z.touchFrame.minX) < 0.01)
        #expect(abs(shift.frame.width - delete.frame.width) < 0.01)
        #expect(abs(shift.frame.minX - (393 - delete.frame.maxX)) < 0.01, "both sides are the same")
        #expect(abs(shift.frame.height - 45) < 0.01)
    }

    /// Catches a layer without the way to the emoji, or with it in another place than beside 123.
    @Test(arguments: layers)
    func theEmojiKeyIsBeside123(layer: KeyLayer) throws {
        for showsGlobe in [true, false] {
            let bottom = KeyLayout.qwerty(layer, showsGlobe: showsGlobe).keys.suffix(showsGlobe ? 5 : 4)
            let other = Key.layer(layer == .letters ? .numbers : .letters)
            #expect(Array(bottom) == (showsGlobe ? [.globe] : []) + [other, .layer(.emoji), .space, .enter])
        }
    }

    /// Catches a key that is not where Apple's keyboard has it, as measured on an iPhone 12 Pro Max with iOS 27.3.
    @Test func eachKeyIsWhereApplesKeyboardHasIt() {
        func frames(_ layer: KeyLayer) -> [KeyLayout.Slot] {
            KeyLayout.qwerty(layer, showsGlobe: false).slots(
                in: CGSize(width: 428, height: 224), lineSpacing: 11, margin: 3.7, lift: 1.5)
        }
        func expect(_ slots: [KeyLayout.Slot], _ key: Key, _ x: CGFloat, _ width: CGFloat, row: CGFloat) {
            let slot = slots.first { $0.key == key }
            let frame = slot?.frame ?? .zero
            #expect(abs(frame.minX - x) < 0.5 && abs(frame.width - width) < 0.5, "\(key): \(frame)")
            #expect(frame.height == 45 && frame.minY == 4 + row * 56, "\(key): \(frame)")
            // What a finger can hit has no holes and does not go beyond the keyboard.
            #expect(slot?.touchFrame.minY == row * 56 && slot?.touchFrame.height == 56, "\(key)")
        }
        let letters = frames(.letters)
        for (key, x, width, row) in [
            (.character("q"), 6.7, 36, 0), (.character("p"), 385.3, 36, 0), (.character("a"), 27.7, 36, 1),
            (.shift, 6.7, 48.7, 2), (.character("z"), 69.7, 36, 2), (.delete, 372.7, 48.7, 2),
            (.layer(.numbers), 6.7, 46.3, 3), (.layer(.emoji), 59, 46.7, 3), (.space, 111.7, 204.7, 3),
            (.enter, 322.3, 99.3, 3),
        ] as [(Key, CGFloat, CGFloat, CGFloat)] {
            expect(letters, key, x, width, row: row)
        }
        expect(frames(.numbers), .character("."), 69.7, 53, row: 2)
    }

    /// Catches a key that is too narrow for a finger once three stand beside the space bar, a space bar that is no
    /// longer the widest, and a Return that moves when the globe appears.
    @Test(arguments: [320, 375, 390, 428, 440, 568, 667, 956] as [CGFloat])
    func theBottomRowFitsFingers(width: CGFloat) throws {
        for layer in Self.layers {
            let rows = [true, false].map {
                KeyLayout.qwerty(layer, showsGlobe: $0).slots(in: CGSize(width: width, height: 216)).suffix(
                    $0 ? 5 : 4)
            }
            for row in rows {
                let space = try #require(row.first { $0.key == .space })
                for slot in row {
                    #expect(slot.touchFrame.width >= 43.99, "\(slot.key)")
                    #expect(slot.key == .space || slot.frame.width < space.frame.width, "\(slot.key)")
                }
            }
            let (withGlobe, plain) = (try #require(rows[0].last), try #require(rows[1].last))
            #expect(abs(withGlobe.frame.minX - plain.frame.minX) < 0.01)
            #expect(abs(withGlobe.frame.width - plain.frame.width) < 0.01)
        }
    }

    /// Catches a row below the emoji without a way back, and groups that have too little room between its keys.
    @Test(arguments: [320, 375, 390, 428, 956] as [CGFloat])
    func theRowBelowTheEmojiHasRoomForTheGroups(width: CGFloat) throws {
        let layout = KeyLayout.qwerty(.emoji, showsGlobe: true)
        #expect(layout.keys == [.layer(.letters), .delete])
        let slots = layout.slots(in: CGSize(width: width, height: 54), lineSpacing: 12)
        #expect(slots.allSatisfy { $0.touchFrame.width >= 44 && $0.touchFrame.height == 54 })
        #expect(slots[0].touchFrame.minX == 0 && slots[1].touchFrame.maxX == width)
        // Nine symbols. A finger that slides along them is not bound to one.
        #expect(slots[1].touchFrame.minX - slots[0].touchFrame.maxX >= 9 * 24)
        #expect(!layout.hasShapes && KeyLayout.clipboard.hasShapes)
        #expect(layout.keys.allSatisfy { layout.menu(for: $0) == nil })
    }

    /// Catches symbols that are not where Apple's keyboard has them, as measured on an iPhone 12 Pro Max with iOS 27.3:
    /// the clock 72.3 points from the left edge, the flag at 356, the others evenly between them, and delete at 402.9.
    @Test func theGroupsAreWhereApplesKeyboardHasThem() {
        let slots = KeyLayout.emoji.slots(in: CGSize(width: 428, height: 56), margin: 3.7)
        let left = slots[0].touchFrame.maxX
        let step = (slots[1].touchFrame.minX - left - EmojiLayout.symbolRoom) / 9
        #expect(abs(left + step / 2 - 72.3) < 1 && abs(left + step * 8.5 - 356) < 1)
        #expect(abs(slots[0].frame.midX - 28.3) < 1 && abs(slots[1].frame.midX - 402.9) < 1)
    }

    /// Catches a row below the copies without a way back, and a note that has no room for its words.
    @Test(arguments: [320, 375, 390, 440, 956] as [CGFloat])
    func theRowBelowTheCopiesHasRoomForTheNote(width: CGFloat) {
        let layout = KeyLayout.clipboard
        #expect(layout.keys == [.layer(.letters), .enter, .delete])
        let slots = layout.slots(in: CGSize(width: width, height: 54), lineSpacing: 12)
        #expect(slots.allSatisfy { $0.touchFrame.width >= 44 && $0.touchFrame.height == 54 })
        #expect(slots[0].touchFrame.minX == 0 && slots[2].touchFrame.maxX == width)
        #expect(slots[1].touchFrame.maxX == slots[2].touchFrame.minX, "no dead gap between the two")
        #expect(slots[1].touchFrame.minX - slots[0].touchFrame.maxX >= 170)
        #expect(layout.keys.allSatisfy { layout.menu(for: $0) == nil })
    }

    @Test(arguments: sizes)
    func keysAreInsideTheViewAndLargeEnough(size: CGSize) {
        let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -0.01, dy: -0.01)
        for layout in Self.layouts {
            for slot in layout.slots(in: size) {
                #expect(bounds.contains(slot.frame))
                #expect(slot.touchFrame.contains(slot.frame))
                #expect(slot.frame.width >= 24, "\(slot.key)")
            }
        }
    }
}

@Suite struct MoneySignTests {
    private func keys(_ layer: KeyLayer, _ currency: String?, isSplit: Bool = false) -> String {
        KeyLayout.qwerty(layer, showsGlobe: false, money: MoneySign(currency: currency))
            .slots(in: CGSize(width: 692, height: 162), isSplit: isSplit)
            .compactMap { if case .character(let text) = $0.key { text } else { nil } }.joined()
    }

    /// Catches a dollar that nobody in the euro area can type any more, a sign that is there twice, and a region without
    /// a sign of its own that gets an empty key.
    @Test(
        arguments: [
            (nil, "$", "€£¥"), ("USD", "$", "€£¥"), ("LKR", "$", "€£¥"), ("CHF", "$", "€£¥"),
            ("EUR", "€", "$£¥"), ("GBP", "£", "€$¥"), ("JPY", "¥", "€£$"), ("INR", "₹", "€£$"),
        ] as [(String?, String, String)])
    func theKeyFollowsTheRegion(currency: String?, sign: String, others: String) {
        #expect(keys(.numbers, currency) == "1234567890-/:;()\(sign)&@\".,?!'")
        #expect(keys(.symbols, currency) == "[]{}#%^*+=_\\|~<>\(others)•.,?!'")
        // In two halves too.
        #expect(keys(.numbers, currency, isSplit: true).contains(")\(sign)&@"))
        #expect(keys(.symbols, currency, isSplit: true).contains(">\(others)•"))
        #expect(keys(.letters, currency) == keys(.letters, nil))
    }

    /// Catches a Row that offers what is on its key already, and one without the dollar.
    @Test(
        arguments: [
            (nil, ["₽", "¥", "€", "¢", "£", "₩"]), ("EUR", ["₽", "¥", "$", "¢", "£", "₩"]),
            ("INR", ["$", "₽", "¥", "€", "¢", "£", "₩"]),
        ] as [(String?, [String])])
    func theRowHasTheOtherCurrencies(currency: String?, others: [String]) throws {
        let money = MoneySign(currency: currency)
        let layout = KeyLayout.qwerty(.numbers, showsGlobe: false, money: money)
        let menu = try #require(layout.menu(for: .character(money.sign)))
        #expect(menu.plain == money.sign)
        #expect(menu.others == others)
        #expect(layout.showing(.letters).showing(.numbers).keys == layout.keys, "after 123 and ABC")
    }
}

/// Shift that turns itself on. The texts are what iOS shows before the cursor.
@Suite struct AutomaticCapitalTests {
    private static let field = UUID()
    private var shift = ShiftState()
    private var now: TimeInterval = 100

    private mutating func report(
        _ before: String?, after: String? = nil, field: UUID? = field, hasText: Bool = true,
        capitals: Capitals = .sentences, wait: TimeInterval = 1
    ) -> Bool {
        now += wait
        return shift.follow(
            CursorContext(before: before, after: after, field: field), hasText: { hasText },
            capitals: capitals, at: now)
    }

    /// Catches a letter that counts as gone because iOS reports the empty field from before it, and a sent message that
    /// nobody notices.
    @Test mutating func itKnowsWhenNothingIsThere() {
        #expect(shift.showsNothing)
        _ = report("", hasText: false)
        #expect(shift.showsNothing)
        _ = type("o")
        #expect(!shift.showsNothing)
        _ = report("", hasText: false, wait: 0.05)
        #expect(!shift.showsNothing, "only late")
        _ = report("o")
        #expect(!shift.showsNothing)
        _ = report("", hasText: false)
        #expect(shift.showsNothing)
    }

    /// Types with the key as it looks then. Returns the text.
    private mutating func type(
        _ keys: String, after before: String = "", capitals: Capitals = .sentences, wait: TimeInterval = 1
    ) -> String {
        var text = before
        for key in keys {
            now += wait
            let typed = shift.type(String(key))
            shift.textChanged(from: text, inserting: typed, capitals: capitals, at: now)
            text += typed
        }
        return text
    }

    /// Catches a missing capital, one too many, and one behind an abbreviation, a number or an address.
    @Test(arguments: [
        ("", true), ("Done. ", true), ("Done.", false), ("Done.  ", true), ("Really? ", true), ("Go! ", true),
        ("a line\n", true), ("a line\n  ", true), ("one ", false), ("one, ", false), ("on", false),
        ("Animals, e.g. ", false), ("at 3 p.m. ", false), ("3.", false), ("costs 3.5 ", false),
        ("example.", false), ("what?", false),
        // Nothing of this is the first letter of a sentence.
        ("\"", true), ("“", true), ("(", true), ("😀", true), ("❤️ ", true), ("🇱🇰 ", true), ("¿", true),
        ("Done. \"", true), ("Done. (", true), ("Done. 😀 ", true), ("a line\n(", true),
        ("He said \"no.\" ", true), ("(Done.) ", true), ("Done.\"", false), ("Done.😀", false),
        ("He said \"", false), ("one (", false), ("one 😀 ", false), ("3 ", false), ("don'", false),
    ])
    func aSentenceStartsWithACapital(before: String, isCapital: Bool) {
        #expect(Capitals.sentences.shift(after: before) == (isCapital ? .nextLetter : .off))
        #expect(Capitals.none.shift(after: before) == .off)
        #expect(Capitals.all.shift(after: before) == .nextLetter)
    }

    @Test(arguments: [
        ("", true), ("Ada ", true), ("Ada", false), ("Ada\n", true), ("Ada (", true), ("Ada \"", true),
        ("O'", false), ("3 ", true), ("😀", true),
    ])
    func aFieldForNamesWantsACapitalOnEachWord(before: String, isCapital: Bool) {
        #expect(Capitals.words.shift(after: before) == (isCapital ? .nextLetter : .off))
    }

    /// Catches a guess where iOS shows nothing. A field for codes needs none.
    @Test mutating func whatCannotBeKnownIsNoCapital() {
        #expect(Capitals.sentences.shift(after: nil) == .off)
        #expect(Capitals.words.shift(after: nil) == .off)
        #expect(Capitals.all.shift(after: nil) == .nextLetter)
        _ = report(nil)
        #expect(shift.mode == .off, "there is a text, and it cannot be seen")
        _ = report(nil, after: "text")
        #expect(shift.mode == .nextLetter, "the cursor is in front of it")
        _ = report("one ")
        _ = report(nil, hasText: false)
        #expect(shift.mode == .nextLetter, "the field is empty")
        _ = report("one ")
        _ = report("", field: nil, hasText: false)
        #expect(shift.mode == .off, "iOS says nothing about the field for a moment")
    }

    /// Catches capitals that come a letter late, or that stay.
    @Test mutating func theyComeWhileTyping() {
        _ = report("", hasText: false)
        #expect(type("hi. how are you? ok") == "Hi. How are you? Ok")
        _ = report("", field: UUID(), hasText: false, capitals: .words)
        #expect(type("ada lovelace", capitals: .words) == "Ada Lovelace")
        _ = report("", field: UUID(), hasText: false, capitals: .all)
        #expect(type("ab 1c", capitals: .all) == "AB 1C")
        _ = report("", field: UUID(), hasText: false, capitals: .none)
        #expect(type("a. b", capitals: .none) == "a. b")
    }

    /// Catches a capital that is stuck after the full stop was deleted, and one that does not come back with the text.
    @Test mutating func theyFollowWhatGoes() {
        _ = report("Done. ")
        #expect(shift.mode == .nextLetter)
        shift.textChanged(from: "Done. ", deleting: 1, capitals: .sentences, at: 200)
        shift.textChanged(from: "Done.", deleting: 1, capitals: .sentences, at: 201)
        #expect(shift.mode == .off)
        shift.textChanged(from: "Done. a", deleting: 1, capitals: .sentences, at: 202)
        #expect(shift.mode == .nextLetter)
        // A dictation, or a suggested word.
        shift.textChanged(from: "Done. ", inserting: "Yes ", capitals: .sentences, at: 203)
        #expect(shift.mode == .off)
        shift.textChanged(from: nil, deleting: 4, capitals: .sentences, at: 204)
        #expect(shift.mode == .nextLetter, "nobody has read the text, and it is known all the same")
        shift.textChanged(from: "A", inserting: "\n", capitals: .sentences, at: 205)
        #expect(shift.mode == .nextLetter)
    }

    /// Catches a swipe on delete that counts what it took twice, because iOS reports it before the keyboard says so.
    @Test mutating func aSwipeBackToTheStartOfASentenceBringsTheCapital() {
        _ = report("Done. world")
        shift.textChanged(from: "Done. world", deleting: 1, capitals: .sentences, at: now)
        for early in ["Done. worl", "Done. w", "Done. "] { _ = report(early, wait: 0.02) }
        shift.textChanged(from: "Done. worl", deleting: 4, capitals: .sentences, at: now)
        _ = report("Done. ", wait: 0.02)
        #expect(shift.mode == .nextLetter)
    }

    /// Catches a capital that is lost because iOS still reports the text from before the space, or nothing at all, and one
    /// that is lost because the next key reads that too.
    @Test mutating func aLateReportChangesNothing() {
        _ = report("Done")
        shift.textChanged(from: "Done", inserting: ".", capitals: .sentences, at: now)
        shift.textChanged(from: "Done", inserting: " ", capitals: .sentences, at: now + 0.1)
        #expect(shift.mode == .nextLetter)
        for late in ["Done.", nil] {
            _ = report(late, wait: 0.02)
            #expect(shift.mode == .nextLetter)
        }
        _ = report("Done. ", wait: 0.02)
        #expect(shift.mode == .nextLetter)
        // Later it is news: somebody has moved the cursor.
        _ = report("Done.")
        #expect(shift.mode == .off)
    }

    /// Catches a capital that comes back although the user has taken it away, and one that never comes again.
    @Test mutating func aTapTakesTheCapitalBackUntilSomethingChanges() {
        _ = report("Done. ")
        shift.tap(at: now)
        #expect(shift.mode == .off && shift.isTakenBack)
        _ = report("Done. ")
        #expect(shift.mode == .off, "iOS reports the same text more than once")
        #expect(type("iPhone. ok", after: "Done. ") == "Done. iPhone. Ok")
        #expect(!shift.isTakenBack)
        shift.tap(at: now + 1)
        _ = report("Done. iPhone. ")
        #expect(shift.mode == .nextLetter, "the cursor has moved")
    }

    /// Catches a tap right after a key that is lost, because iOS shows less of a long text a moment later.
    @Test mutating func aTapRightAfterAKeyCounts() {
        _ = report("A long text. so")
        shift.textChanged(from: "A long text. so", inserting: " ", capitals: .sentences, at: now)
        shift.tap(at: now + 0.05)
        _ = report("so ", wait: 0.1)
        #expect(shift.mode == .nextLetter)
    }

    /// Catches a lock that needs a third tap when shift was already on.
    @Test mutating func twoQuickTapsLockAlsoWhenShiftIsOnByItself() {
        _ = report("", hasText: false)
        shift.tap(at: 200)
        shift.tap(at: 200.2)
        #expect(shift.mode == .locked)
        #expect(type("ok. no") == "OK. NO")
        _ = report("OK. ")
        #expect(shift.mode == .locked, "the cursor may move")
        shift.tap(at: 300)
        shift.tap(at: 300.2)
        #expect(shift.mode == .nextLetter, "the first one ended the lock")
    }

    /// Catches a single shift that waits for a letter that comes much later.
    @Test(arguments: [(0, " "), (1, ""), (0, "\n"), (0, "word ")] as [(Int, String)])
    mutating func aSingleShiftEndsWithEveryChange(deleted: Int, text: String) {
        _ = report("so on")
        shift.tap(at: now)
        #expect(shift.mode == .nextLetter)
        shift.textChanged(
            from: "so on", deleting: deleted, inserting: text, capitals: .none, at: now + 1)
        #expect(shift.mode == .off)
    }

    @Test mutating func aSingleShiftEndsWhenTheCursorMoves() {
        _ = report("so on")
        shift.tap(at: now)
        _ = report("so ", after: "on")
        #expect(shift.mode == .off)
    }

    /// Catches caps lock behind 123, and a new field that begins with the capitals of the last one.
    @Test mutating func theLettersComeBackWithoutCapsLock() {
        _ = report("so on")
        shift.lock()
        shift.startOver()
        #expect(shift.mode == .off)
        _ = report("So. ")
        shift.lock()
        shift.startOver()
        #expect(shift.mode == .nextLetter)

        shift.lock()
        let isSameNew = report("So. ")
        let isOtherNew = report("so on", field: UUID())
        #expect(!isSameNew && isOtherNew)
        #expect(shift.mode == .off)
    }

    /// Catches a small letter under a held shift that was on by itself, and a held shift that ends after one letter or not
    /// at all.
    @Test mutating func aHeldShiftMakesCapitalsUntilItLifts() {
        _ = report("", hasText: false)
        shift.press(at: now)
        #expect(shift.mode == .nextLetter, "only lifting the finger takes the capital back")
        let text = type("usa")
        #expect(text == "USA")
        shift.lift()
        #expect(shift.mode == .off)
        #expect(type("x", after: text) == "USAx")

        // Two quick thumbs: shift has lifted before the letter is typed.
        _ = report("Done. ")
        shift.press(at: now)
        shift.lift()
        #expect(type("a", after: "Done. ") == "Done. a")
    }

    /// Catches a drop of water on shift that takes the capital away when iOS takes the drop away.
    @Test mutating func aTouchThatIOSTakesAwayIsNoTap() {
        for (text, mode) in [("Done. ", ShiftState.Mode.nextLetter), ("so on", .off)] {
            _ = report(text)
            shift.press(at: now)
            shift.lift(isTap: false)
            #expect(shift.mode == mode)
        }
    }
}

@Suite struct ShiftStateTests {
    @Test func voiceOverCanLockCapitalsWithoutADoubleTap() {
        var shift = ShiftState()
        shift.lock()
        #expect(shift.type("a") == "A")
        #expect(shift.type("b") == "B")
        shift.tap(at: 1)
        #expect(shift.mode == .off)
    }

    private var shift = ShiftState()

    @Test mutating func aTapCapitalizesOneLetter() {
        shift.tap(at: 0)
        #expect(shift.type("a") == "A")
        #expect(shift.type("b") == "b")
    }

    @Test mutating func aDoubleTapLocks() {
        shift.tap(at: 0)
        shift.tap(at: 0.2)
        #expect(shift.type("a") + shift.type("b") == "AB")
        shift.tap(at: 5)
        #expect(shift.type("c") == "c")
    }

    @Test mutating func twoSlowTapsTurnItOff() {
        shift.tap(at: 0)
        shift.tap(at: 1)
        #expect(shift.type("a") == "a")
    }

    @Test mutating func aLetterBetweenTwoTapsIsNoDoubleTap() {
        shift.tap(at: 0)
        _ = shift.type("a")
        shift.tap(at: 0.1)
        #expect(shift.mode == .nextLetter)
    }

    @Test mutating func punctuationUsesUpTheShift() {
        shift.tap(at: 0)
        #expect(shift.type(".") == ".")
        #expect(shift.mode == .off)
    }
}

@Suite struct DeleteRepeatTests {
    /// Catches words that go before Apple's would. Somebody who counts on its pause loses more than they meant.
    @Test func wordsGoAfterTwoAndAHalfSeconds() {
        let first = (1...40).first { DeleteRepeat.count(tick: $0, before: "some words") > 1 }
        #expect(first == 21)
        #expect(DeleteRepeat.delay == 0.5 && DeleteRepeat.interval == 0.1)
    }

    @Test func startsWithCharacters() {
        #expect((1...20).allSatisfy { DeleteRepeat.count(tick: $0, before: "some words") == 1 })
        // The finger feels the difference.
        #expect(!DeleteRepeat.isWord(tick: 20) && DeleteRepeat.isWord(tick: 21))
    }

    @Test(arguments: [
        ("one two", 3), ("one two  ", 5), ("one", 3), ("  ", 2), ("Hi 👩‍💻", 1), ("a\n", 2),
        ("so well-known", 5), ("so well-", 5), ("example.org/path", 4), ("example.org", 3),
        ("snake_case ", 5),
        ("Done. ", 6), ("wait...", 7), ("--", 2),
    ])
    func thenDeletesWords(context: String, expected: Int) {
        #expect(DeleteRepeat.count(tick: 21, before: context) == expected)
        #expect(DeleteRepeat.count(tick: 22, before: context) == 0, "words are slower than characters")
        #expect(DeleteRepeat.count(tick: 23, before: context) == expected)
    }

    @Test(arguments: [nil, ""] as [String?])
    func deletesOneCharacterWhenNothingIsVisible(context: String?) {
        #expect(DeleteRepeat.count(tick: 30, before: context) == 1)
    }

    /// The finger already deleted one character when it landed.
    @Test(
        arguments: [
            ("one two", 2), ("one two ", 3), ("well-known", 4), ("well-", 4), ("a", 0), ("", 0), (nil, 0),
            ("Hi 👩‍💻", 0),
        ] as [(String?, Int)])
    func aSwipeDeletesTheRestOfTheWord(context: String?, expected: Int) {
        #expect(DeleteRepeat.restOfWord(before: context, hadSelection: false) == expected)
    }

    @Test func aSwipeOnASelectionLeavesTheWordBeforeIt() {
        #expect(DeleteRepeat.restOfWord(before: "one two", hadSelection: true) == 0)
    }
}

@Suite struct ClipboardLayoutTests {
    /// Catches a fourth card on a large iPhone, two on a small one, cards that are wider than the screen, and a list
    /// that turns into cards when the phone turns.
    @Test(
        arguments: [
            (320, 3), (375, 3), (390, 3), (402, 3), (430, 3), (440, 3), (667, 4), (844, 6), (956, 6), (0, 3),
        ] as [(CGFloat, Int)])
    func threeCardsOnEveryIPhone(width: CGFloat, expected: Int) {
        let columns = ClipboardLayout.columns(in: width, isList: false, hasLargeText: false)
        #expect(columns == expected)
        #expect(ClipboardLayout.columns(in: width, isList: false, hasLargeText: true) == 1)
        #expect(ClipboardLayout.columns(in: width, isList: true, hasLargeText: false) == 1)
        guard width > 0 else { return }
        for columns in [columns, 1] {
            let card = ClipboardLayout.cardWidth(in: width, columns: columns)
            let used = CGFloat(columns) * card + CGFloat(columns - 1) * 6 + 16
            #expect(used <= width, "nothing sticks out")
            #expect(used > width - CGFloat(columns), "nothing is wasted")
        }
    }
}
