import CoreGraphics
import Testing

@testable import EzraFormatting

/// The keyboard as it is on a phone, with the bar above the keys.
private struct Phone: CustomTestStringConvertible {
    let width: CGFloat
    let isUpright: Bool

    static let all =
        [320, 375, 390, 440].map { Phone(width: $0, isUpright: true) }
        + [667, 956].map { Phone(width: $0, isUpright: false) }

    var testDescription: String { "\(Int(width)) points\(isUpright ? "" : ", on its side")" }
    var topBar: CGFloat { isUpright ? 48 : 44 }
    var sideMargin: CGFloat { isUpright ? 5 : 20 }

    /// Every key that opens a menu. The frames are in the keyboard's own view.
    var held: [(key: Key, menu: KeyMenu, frame: CGRect, touchFrame: CGRect, row: HoldRow)] {
        // The one for money is longest where the sign of the region is not one of Apple's.
        let layouts = [KeyLayer.letters, .numbers, .symbols].map {
            KeyLayout.qwerty($0, showsGlobe: false, money: MoneySign(currency: "INR"))
        }
        let size = CGSize(width: width, height: isUpright ? 216 : 162)
        return layouts.flatMap { layout in
            layout.slots(in: size, lineSpacing: isUpright ? 12 : 8, margin: isUpright ? 0 : 3)
                .map { (layout, $0) }
        }.compactMap { layout, slot in
            guard let menu = layout.menu(for: slot.key) else { return nil }
            let frame = slot.frame.offsetBy(dx: 0, dy: topBar)
            return (
                slot.key, menu, frame, slot.touchFrame.offsetBy(dx: 0, dy: topBar),
                HoldRow(
                    count: menu.count, above: frame, width: width, sideMargin: sideMargin,
                    itemSize: CGSize(width: 42, height: isUpright ? 48 : 44))
            )
        }
    }

    func held(_ key: Key) throws -> (menu: KeyMenu, frame: CGRect, row: HoldRow) {
        let held = try #require(held.first { $0.key == key })
        return (held.menu, held.frame, held.row)
    }
}

private let phone = Phone(width: 390, isUpright: true)

@Suite struct KeyMenuTests {
    /// Catches a Row on #+=, where the key with the same name goes back to the numbers, one on a key that has nothing to
    /// offer, and one that is missing.
    @Test func onlyKeysThatOfferSomethingOpenARow() {
        let letters = KeyLayout.qwerty(.letters, showsGlobe: true)
        let opening = letters.keys.filter { letters.menu(for: $0) != nil }
        #expect(Set(opening) == Set("acdeghiklnorstuwyz".map { .character(String($0)) } + [.layer(.numbers)]))
        for (layer, expected) in [(KeyLayer.numbers, "0-/$&\".?!'"), (.symbols, "%=.?!'")] {
            let layout = KeyLayout.qwerty(layer, showsGlobe: true)
            let opening = layout.keys.filter { layout.menu(for: $0) != nil }
            #expect(Set(opening) == Set(expected.map { .character(String($0)) }), "\(layer)")
        }
    }

    /// Catches a sign that is missing or in another order than Apple's, and a key whose tap types something else than its
    /// Row does without a slide.
    @Test(arguments: [
        ("0", "°"), ("-", "\u{2013}\u{2014}•"), ("/", "\\"), ("$", "₽¥€¢£₩"), ("&", "§"), ("\"", "«»„“”"),
        (".", "…"), ("?", "¿"), ("!", "¡"), ("'", "`‘’"),
    ])
    func aHeldNumberOrSymbolOffersApplesSigns(key: String, others: String) throws {
        let menu = try #require(KeyLayout.qwerty(.numbers, showsGlobe: false).menu(for: .character(key)))
        #expect(menu.plain == key)
        #expect(menu.others.joined() == others)
    }

    /// Catches an accent under the wrong letter, and one that is stored as two characters, of which the delete key
    /// would leave a half.
    @Test func everyAccentBelongsToItsLetter() throws {
        for (letter, accents) in KeyMenu.accents {
            #expect(Set(accents).count == accents.count)
            for accent in accents {
                #expect(accent.unicodeScalars.count == 1, "\(accent)")
                let name = try #require(accent.unicodeScalars.first?.properties.name)
                let words = name.split(separator: " ").prefix { $0 != "WITH" }
                let base = try #require(words.last)
                // The Icelandic one that has a name of its own.
                let isEth = accent == "ð" && letter == "d"
                #expect(
                    name.hasPrefix("LATIN SMALL") && (isEth || base.hasPrefix(letter.uppercased())),
                    "\(name)")
            }
        }
    }

    /// Catches a capital that becomes two letters, as Swift's own "SS" does, and a second plain I in the Row of I.
    @Test func everyCapitalIsOneLetter() {
        for accent in KeyMenu.accents.values.joined() {
            let capital = ShiftState.Mode.locked.apply(to: accent)
            #expect(capital.count == 1, "\(capital)")
            #expect((capital != accent) == !["ß", "ı"].contains(accent), "\(capital)")
        }
    }

    /// Catches the plain letter in the wrong place, and an accent that gets lost when it moves there.
    @Test func thePlainLetterMovesAboveTheFinger() {
        let menu = KeyMenu(plain: "n", others: ["ñ", "ń"])
        #expect(menu.items(plainAt: 0) == ["n", "ñ", "ń"])
        #expect(menu.items(plainAt: 1) == ["ñ", "n", "ń"])
        #expect(menu.items(plainAt: 2) == ["ñ", "ń", "n"])
        #expect(KeyMenu(plain: nil, others: [".", ","]).items(plainAt: 1) == [".", ","])
    }
}

@Suite struct HoldItemTests {
    /// Catches a letter that VoiceOver no longer reads, or that the UI tests no longer find.
    @Test func aLetterIsDrawnSpokenAndNamedAsItself() {
        let item = HoldItem(character: "É")
        #expect(item.title == "É")
        #expect(item.spoken == "É")
        #expect(item.identifier == "row-É")
        #expect(item.isCharacter)
        #expect(item.symbol == nil && !item.isDestructive)
    }

    /// Catches a copied text that is read aloud, or that is in the name of an element, which every tool for
    /// accessibility can read.
    @Test func aCopiedTextIsOnlyDrawn() {
        let copied = "a made-up password"
        let item = HoldItem(title: copied, spoken: "Last copy", place: 1)
        #expect(item.title == copied)
        #expect(item.spoken == "Last copy")
        #expect(item.identifier == "row-1")
        #expect(!item.isCharacter, "a word would be spelled out")
    }
}

@Suite struct HoldRowTests {
    /// Catches a bar that iOS cuts off at an edge, that covers the held key, or whose items are too narrow to hit.
    @Test(arguments: Phone.all)
    private func theBarStaysInTheKeyboardAndAboveItsKey(phone: Phone) {
        for (key, menu, frame, _, row) in phone.held {
            #expect(row.frame.minX >= phone.sideMargin - 0.01, "\(key)")
            #expect(row.frame.maxX <= phone.width - phone.sideMargin + 0.01, "\(key)")
            #expect(row.frame.minY >= 2, "\(key)")
            #expect(row.frame.maxY <= frame.minY, "\(key)")
            // All twelve of the letter A, on the narrowest iPhone without a zoomed display.
            #expect(row.itemWidth >= (phone.width < 375 ? 25 : 30), "\(key)")
            #expect(abs(row.itemFrame(menu.count - 1).maxX - row.frame.width) < 0.01, "\(key)")
        }
    }

    /// Catches a plain letter that is not above the finger, where the finger would choose an accent at once.
    @Test(arguments: Phone.all)
    private func thePlainLetterIsAboveTheFinger(phone: Phone) {
        for (key, _, frame, _, row) in phone.held {
            let item = row.itemFrame(row.itemAboveKey).offsetBy(dx: row.frame.minX, dy: 0)
            #expect(item.minX <= frame.midX && frame.midX < item.maxX, "\(key)")
        }
    }

    /// Catches a change to the sizes that were chosen: against the left edge, against the right one, and centred.
    @Test func theBarIsWhereTheDesignHasIt() throws {
        let e = try phone.held(.character("e"))
        #expect(e.row.frame == CGRect(x: 5, y: 3, width: 380, height: 48))
        #expect(
            e.menu.items(plainAt: e.row.itemAboveKey)
                == ["è", "é", "e", "ê", "ë", "ē", "ė", "ę", "ě", "ẽ"])
        let l = try phone.held(.character("l"))
        #expect(l.row.frame == CGRect(x: 385 - 4 * 42, y: 57, width: 4 * 42, height: 48))
        #expect(l.menu.items(plainAt: l.row.itemAboveKey) == ["ł", "ľ", "ļ", "l"])
        let n = try phone.held(.character("n"))
        #expect(abs(n.row.frame.midX - n.frame.midX) < 0.01)
        #expect(n.row.itemAboveKey == 2)
    }
}

/// The two items over a card of the clipboard: 112 by 44 points, above a card in three columns.
@Suite struct CardRowTests {
    private static let cards = [320, 390, 440].flatMap { width in
        [0, 1, 2].flatMap { column in
            // The first row starts right below the bar.
            [48, 133].map { y in
                let cardWidth = (width - 28) / 3
                return (
                    width: width,
                    frame: CGRect(x: 8 + (cardWidth + 6) * column, y: y, width: cardWidth, height: 79)
                )
            }
        }
    }

    /// Catches a bar that iOS cuts off over the first row of cards or at the right edge, and a card that is deleted
    /// because the finger only rested on it.
    @Test(arguments: cards)
    func holdingACardChoosesNothingYet(width: Int, card: CGRect) {
        let row = HoldRow(
            count: 2, above: card, width: CGFloat(width), sideMargin: 5,
            itemSize: CGSize(width: 112, height: 44))
        #expect(row.itemWidth == 112)
        #expect(row.frame.minX >= 5 && row.frame.maxX <= CGFloat(width - 5))
        #expect(row.frame.minY >= 2 && row.frame.maxY <= card.minY)

        let finger = CGPoint(x: card.midX, y: card.midY)
        var menu = HoldMenu(row: row, hasPlainItem: false, finger: finger)
        _ = menu.slide(to: CGPoint(x: finger.x + 6, y: finger.y))
        #expect(menu.chosen == nil)
        #expect(menu.letGo() == .stayOpen)
        for index in 0..<2 {
            let item = row.itemFrame(index).offsetBy(dx: row.frame.minX, dy: row.frame.minY)
            var tapped = menu
            _ = tapped.land(at: CGPoint(x: item.midX, y: item.midY))
            #expect(tapped.letGo() == .choose(index))
        }
    }

    /// A card is almost twice as high as a key. Catches a slide that chooses nothing, although the bar shows its items,
    /// because the finger landed on the lower edge of the card.
    @Test(arguments: cards)
    func aSlideChoosesFromAnywhereOnTheCard(width: Int, card: CGRect) {
        let row = HoldRow(
            count: 2, above: card, width: CGFloat(width), sideMargin: 5,
            itemSize: CGSize(width: 112, height: 44))
        for y in [card.minY + 0.5, card.midY, card.maxY - 0.5] {
            let finger = CGPoint(x: card.midX, y: y)
            for (x, expected) in [(row.frame.minX + 30, 0), (row.frame.maxX - 30, 1)] {
                var menu = HoldMenu(row: row, hasPlainItem: false, finger: finger)
                // Nobody slides quite level.
                _ = menu.slide(to: CGPoint(x: x, y: y + 12))
                #expect(menu.letGo() == .choose(expected), "\(x), \(y)")
            }
        }
    }
}

@Suite struct HoldMenuTests {
    private func open(_ key: Key, at finger: CGPoint? = nil) throws -> (HoldMenu, CGPoint) {
        let held = try phone.held(key)
        let finger = finger ?? CGPoint(x: held.frame.midX, y: held.frame.midY)
        return (HoldMenu(row: held.row, hasPlainItem: held.menu.plain != nil, finger: finger), finger)
    }

    private func move(_ point: CGPoint, _ x: CGFloat, _ y: CGFloat = 0) -> CGPoint {
        CGPoint(x: point.x + x, y: point.y + y)
    }

    /// Catches an accent instead of the letter for a finger that lands near the edge of its key, where the item
    /// above it is a neighbour, and for one that is not quite still.
    @Test(arguments: Phone.all)
    private func lettingGoWithoutASlideTypesThePlainLetter(phone: Phone) {
        for (key, menu, _, touchFrame, row) in phone.held where menu.plain != nil {
            for x in stride(from: touchFrame.minX + 0.5, to: touchFrame.maxX, by: 4) {
                for y in [touchFrame.minY + 0.5, touchFrame.maxY - 0.5] {
                    let finger = CGPoint(x: x, y: y)
                    var menu = HoldMenu(row: row, hasPlainItem: true, finger: finger)
                    var felt = false
                    for wobble in [-8, 8, 0] as [CGFloat] {
                        if menu.slide(to: move(finger, wobble, wobble)) { felt = true }
                    }
                    #expect(!felt, "\(key) at \(finger)")
                    #expect(menu.letGo() == .choose(row.itemAboveKey), "\(key) at \(finger)")
                }
            }
        }
    }

    /// Catches a highlight that jumps over an item, ticks twice for one, or does not come back with the finger.
    @Test func aSlideGoesFromItemToItemAndBack() throws {
        var (menu, finger) = try open(.character("e"))
        var steps: [Int?] = []
        for x in [20, 42, 50, 84, 42, 0, -42] as [CGFloat] {
            let isNew = menu.slide(to: move(finger, x))
            steps.append(isNew ? menu.chosen : nil)
        }
        #expect(steps == [nil, 3, nil, 4, 3, 2, 1])
        #expect(menu.letGo() == .choose(1))
    }

    /// Catches a last item that is hard to hit, and a letter that is typed although the finger left every item.
    @Test func aSlideOffEveryItemChoosesNothing() throws {
        for (offset, expected) in [
            (CGPoint(x: 150, y: 0), HoldMenu.LetGo.choose(5)), (CGPoint(x: 230, y: 0), .cancel),
            (CGPoint(x: 0, y: 60), .cancel), (CGPoint(x: 0, y: -40), .choose(1)),
            (CGPoint(x: 0, y: -150), .cancel),
        ] {
            var (menu, finger) = try open(.character("s"))
            let isNew = menu.slide(to: move(finger, offset.x, offset.y))
            if expected == .cancel { #expect(!isNew, "nothing to feel at \(offset)") }
            #expect(menu.letGo() == expected, "\(offset)")
        }
    }

    /// Catches a Row that closes, or types a full stop, when a finger only held 123.
    @Test func letting123GoWithoutASlideLeavesTheRowOpen() throws {
        var (menu, finger) = try open(.layer(.numbers))
        #expect(menu.chosen == nil)
        let isNew = menu.slide(to: move(finger, 6, -6))
        #expect(!isNew)
        #expect(menu.letGo() == .stayOpen)
        #expect(!menu.isHeld)
    }

    @Test func aSlideFrom123ChoosesTheSymbolAboveTheFinger() throws {
        var (menu, finger) = try open(.layer(.numbers))
        let isNew = menu.slide(to: CGPoint(x: menu.row.frame.minX + 2.5 * 42, y: finger.y))
        #expect(isNew)
        #expect(menu.letGo() == .choose(2))
    }

    /// Catches a tap beside the open bar that types the nearest symbol instead of closing it.
    @Test func aTapInAnOpenRowChoosesOrClosesIt() throws {
        for (x, y, expected) in [
            (0.5, 0, HoldMenu.LetGo.choose(0)), (6.5, 20, .choose(6)), (7.2, 0, .cancel), (3.5, 40, .cancel),
            (3.5, -40, .cancel),
        ] as [(CGFloat, CGFloat, HoldMenu.LetGo)] {
            var (menu, _) = try open(.layer(.numbers))
            _ = menu.letGo()
            let point = CGPoint(x: menu.row.frame.minX + x * 42, y: menu.row.frame.midY + y)
            let isOnItem = menu.land(at: point)
            #expect(isOnItem == (expected != .cancel))
            #expect(menu.letGo() == expected, "\(x), \(y)")
        }
    }

    /// Catches a next letter that is lost in fast typing, because the Row of the last one takes its finger. In the
    /// Row of 123 a second finger has to choose instead, until the first one has chosen something.
    @Test func theNextFingerTypesUnlessTheRowWaitsForAChoice() throws {
        var (letter, finger) = try open(.character("e"))
        #expect(letter.nextFingerTypes)
        _ = letter.slide(to: move(finger, 0, 100))
        #expect(letter.chosen == nil && letter.nextFingerTypes)

        var (symbols, start) = try open(.layer(.numbers))
        #expect(!symbols.nextFingerTypes)
        _ = symbols.slide(to: move(start, 60))
        #expect(symbols.nextFingerTypes)

        (symbols, _) = try open(.layer(.numbers))
        _ = symbols.letGo()
        _ = symbols.land(at: CGPoint(x: symbols.row.frame.midX, y: symbols.row.frame.midY))
        #expect(symbols.chosen == 3 && !symbols.nextFingerTypes)
    }
}
