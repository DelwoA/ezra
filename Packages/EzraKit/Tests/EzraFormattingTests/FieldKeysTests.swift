import CoreGraphics
import Testing

@testable import EzraFormatting

private let upright = CGSize(width: 428, height: 224)

private func layout(
    _ field: FieldKind, _ layer: KeyLayer = .letters, showsGlobe: Bool = false, region: String? = "LK"
) -> KeyLayout {
    .qwerty(layer, showsGlobe: showsGlobe, field: field, endings: WebEndings(region: region))
}

/// As the keyboard places them on an iPhone 12 Pro Max.
private func slots(_ layout: KeyLayout, _ size: CGSize = upright) -> [KeyLayout.Slot] {
    layout.slots(in: size, lineSpacing: 11, margin: 3.7, lift: 1.5)
}

private func lastRow(_ slots: [KeyLayout.Slot]) -> [KeyLayout.Slot] {
    let y = slots.map(\.touchFrame.minY).max()
    return slots.filter { $0.touchFrame.minY == y }
}

private func names(_ slots: [KeyLayout.Slot]) -> String {
    slots.map { slot in
        switch slot.key {
        case .character(let text): text
        case .layer(.letters): "ABC"
        case .layer(.numbers): "123"
        case .layer(.emoji): "emoji"
        case .enter: "return"
        default: "\(slot.key)"
        }
    }.joined(separator: " ")
}

@Suite struct FieldKeysTests {
    private static let fields: [FieldKind] = [
        .text, .address, .webSearch, .mail, .social, .numbers, .digits(sign: "."),
    ]
    private static let layers: [KeyLayer] = [.letters, .numbers, .symbols]

    /// Catches a key that is not where Apple's keyboard has it in such a field, as measured on an iPhone 12 Pro Max with
    /// iOS 27.3: the left edge and the width.
    @Test(
        arguments: [
            (.address, "123 emoji . / .com return", [111.9, 182.2, 252, 322.3], [64, 64, 64, 99.3]),
            // Apple's full stop is 36 wide. A finger gets 44 here, and 6 of them are the space between two keys.
            (.webSearch, "123 emoji space . return", [111.9, 309.8, 354], [191.8, 38, 67.3]),
            (.mail, "123 emoji space @ . return", [111.9, 217, 269.6, 322.3], [99, 46.5, 46.5, 99.3]),
            (.social, "123 emoji space @ #", [111.9, 322, 374.8], [204.7, 46.5, 46.5]),
        ] as [(FieldKind, String, [CGFloat], [CGFloat])])
    func theLastRowIsApples(field: FieldKind, keys: String, x: [CGFloat], widths: [CGFloat]) {
        let row = lastRow(slots(layout(field)))
        #expect(names(row) == keys)
        #expect(
            zip(row.dropFirst(2), zip(x, widths)).allSatisfy {
                abs($0.frame.minX - $1.0) < 0.7 && abs($0.frame.width - $1.1) < 0.7
            }, "\(row.map(\.frame))")
        #expect(abs(row[0].frame.minX - 6.7) < 0.5 && abs(row[1].frame.minX - 59) < 0.5)
    }

    /// Catches signs that stay where the user has gone to the numbers, and a web search that loses its full stop there.
    @Test func onTheNumbersTheLastRowIsTheOrdinaryOne() {
        for layer in [KeyLayer.numbers, .symbols] {
            for field in [FieldKind.text, .address, .mail, .social] {
                #expect(names(lastRow(slots(layout(field, layer)))) == "ABC emoji space return", "\(field)")
            }
            #expect(names(lastRow(slots(layout(.webSearch, layer)))) == "ABC emoji space . return")
            #expect(names(lastRow(slots(layout(.numbers, layer)))) == "ABC space return")
        }
        // After 123 and ABC it is still the same field.
        let back = layout(.mail).showing(.numbers).showing(.letters)
        #expect(back.keys == layout(.mail).keys)
        #expect(back.menu(for: .character(".")) == layout(.mail).menu(for: .character(".")))
    }

    /// Catches a key that is too narrow for a finger once the globe is there too, a gap or two keys at one place, and two
    /// full stops that light up together.
    @Test(arguments: [320, 375, 390, 414, 440, 667] as [CGFloat])
    func everyRowFitsFingers(width: CGFloat) {
        for field in Self.fields {
            for layer in Self.layers {
                for showsGlobe in [false, true] {
                    let size = CGSize(width: width, height: 216)
                    let layout = layout(field, layer, showsGlobe: showsGlobe)
                    let slots = slots(layout, size)
                    #expect(Set(slots.map(\.place)).count == slots.count)
                    let row = lastRow(slots)
                    #expect(row.first?.touchFrame.minX == 0 && row.last?.touchFrame.maxX == width)
                    for slot in row where width > 320 || slot.key == .space {
                        #expect(
                            slot.touchFrame.width >= (slot.key.isLetterWide(in: field) ? 36 : 43.99),
                            "\(slot.key) in \(field), \(layer), globe \(showsGlobe)")
                    }
                    for (one, next) in zip(row, row.dropFirst()) {
                        #expect(abs(one.touchFrame.maxX - next.touchFrame.minX) < 0.01)
                    }
                }
            }
        }
    }

    /// The same on the narrowest screen there is, a zoomed one, with a globe. It has seven keys in a mail field.
    @Test func sevenKeysFitOnTheNarrowestScreen() {
        for field in [FieldKind.address, .mail] {
            let row = lastRow(slots(layout(field, showsGlobe: true), CGSize(width: 320, height: 216)))
            #expect(row.count == 7)
            #expect(row.allSatisfy { $0.touchFrame.width >= 43.99 }, "\(row.map(\.touchFrame.width))")
        }
    }

    /// Catches a field that opens with the wrong keys.
    @Test func eachFieldStartsWithItsKeys() {
        #expect(Self.fields.filter { $0.home == .numbers } == [.numbers, .digits(sign: ".")])
        #expect(Self.fields.filter(\.isProse) == [.text, .webSearch, .social])
    }

    // MARK: Holding

    /// Catches ".COM", which nobody writes.
    @Test func dotComHasNoCapitals() {
        #expect(ShiftState.Mode.nextLetter.apply(to: ".com") == ".com")
        #expect(ShiftState.Mode.locked.apply(to: ".com") == ".com")
    }

    /// Catches an ending of the region that is missing, there twice, or that nobody can register.
    @Test(
        arguments: [
            ("LK", ".lk .us .edu .org .net"), ("GB", ".uk .us .edu .org .net"), ("US", ".us .edu .org .net"),
            ("419", ".us .edu .org .net"), ("XK", ".us .edu .org .net"), (nil, ".us .edu .org .net"),
        ] as [(String?, String)])
    func theRegionHasItsEnding(region: String?, others: String) throws {
        let menu = try #require(layout(.address, region: region).menu(for: .character(".com")))
        #expect(menu.plain == ".com")
        #expect(menu.others.joined(separator: " ") == others)
        #expect(menu.hasWords && !KeyMenu(plain: "e", others: ["é"]).hasWords)
        #expect(layout(.mail, region: region).menu(for: .character(".")) == menu, "the same in a mail field")
    }

    /// Catches an order that is not Apple's. The one above the finger is ".com".
    @Test func theEndingsAreInApplesOrder() throws {
        let layout = layout(.address)
        let key = try #require(slots(layout).first { $0.key == .character(".com") })
        let menu = try #require(layout.menu(for: key.key))
        let row = HoldRow(
            count: menu.count, above: key.frame, width: 428, sideMargin: 5,
            itemSize: CGSize(width: 60, height: 48))
        #expect(menu.items(plainAt: row.itemAboveKey) == [".lk", ".us", ".edu", ".com", ".org", ".net"])
    }

    /// Catches a full stop that offers endings where there is no address, and an address in which nobody can move the
    /// cursor.
    @Test func aHeldFullStop() {
        for field in Self.fields {
            let letters = layout(field)
            #expect((letters.menu(for: .character(".")) != nil) == (field == .mail), "\(field)")
            #expect(letters.isTrackpad(.character(".")) == (field == .address), "\(field)")
            #expect(letters.isTrackpad(.space) && !letters.isTrackpad(.character("/")))
            let numbers = layout(field, .numbers)
            #expect(numbers.menu(for: .character("."))?.others == ["…"])
            #expect(!numbers.isTrackpad(.character(".")), "there is a space bar")
        }
        #expect(layout(.mail).menu(for: .character("@")) == nil)
    }

    /// Catches a ".com" above the finger that is cut off, and a mail field where VoiceOver cannot type ".com".
    @Test func whatIsAboveAKeyAndWhatVoiceOverOffers() throws {
        #expect(!layout(.address).hasPopup(.character(".com")) && layout(.address).hasPopup(.character(".")))
        let menu = try #require(layout(.mail).menu(for: .character(".")))
        #expect(menu.items(besides: ".").contains(".com"))
        #expect(!menu.items(besides: ".com").contains(".com"))
    }

    // MARK: The pad

    /// Catches a digit that is not where Apple's pad has it.
    @Test func thePadIsApples() {
        let slots = slots(.pad(sign: ".", showsGlobe: false))
        #expect(names(slots) == "1 2 3 4 5 6 7 8 9 . 0 delete")
        for (index, slot) in slots.enumerated() {
            let x: CGFloat = [4.9, 145.5, 286.8][index % 3]
            #expect(abs(slot.frame.minX - x) < 1 && abs(slot.frame.width - 134.5) < 1, "\(slot.key)")
            #expect(slot.frame.height == 50 && slot.frame.minY == 2 + CGFloat(index / 3) * 56)
        }
        let layout = KeyLayout.pad(sign: ".", showsGlobe: false)
        #expect(layout.keys.filter { !layout.hasShape($0) } == [.character("."), .delete])
        #expect(layout.keys.allSatisfy { !layout.hasPopup($0) && layout.menu(for: $0) == nil })
        #expect(!layout.keys.contains(.space) && !layout.keys.contains(.layer(.emoji)))
    }

    /// Catches a 0 that slides to the left where nothing stands below the 7, an empty place that types something, and a
    /// globe or a sign that is too narrow or missing.
    @Test(arguments: [320, 375, 428] as [CGFloat])
    func thePlaceBelowTheSeven(width: CGFloat) throws {
        for (sign, showsGlobe, expected) in [
            (nil, false, []), (nil, true, [.globe]), (",", false, [.character(",")]),
            (",", true, [.globe, .character(",")]), ("+", false, [.character("+")]),
        ] as [(String?, Bool, [Key])] {
            let slots = slots(
                .pad(sign: sign, showsGlobe: showsGlobe), CGSize(width: width, height: 216))
            let zero = try #require(slots.first { $0.key == .character("0") })
            let eight = try #require(slots.first { $0.key == .character("8") })
            #expect(abs(zero.frame.minX - eight.frame.minX) < 0.01)
            let corner = slots.filter { $0.frame.midX < width / 3 && $0.frame.midY > 162 }
            #expect(corner.map(\.key) == expected)
            #expect(corner.allSatisfy { $0.touchFrame.width >= 44 })
            let hit = slots.filter { $0.touchFrame.contains(CGPoint(x: 10, y: 200)) }
            #expect(hit.map(\.key) == Array(expected.prefix(1)))
        }
        let phone = KeyLayout.pad(sign: "+", showsGlobe: false)
        #expect(phone.menu(for: .character("+")) == KeyMenu(plain: "+", others: ["*", "#"]))
    }

    // MARK: On its side

    /// Catches a left half that changes with the field, a gap that is no longer a V, and an extra key that is narrower than
    /// a letter.
    @Test(
        arguments: [
            (.address, ". / .com return"), (.mail, "space @ . return"), (.social, "space @ # return"),
            (.webSearch, "space . return"),
        ] as [(FieldKind, String)])
    func inTwoHalvesOnlyTheKeysBesideReturnChange(field: FieldKind, right: String) throws {
        for width in [692, 618, 578] as [CGFloat] {
            func halves(_ field: FieldKind, _ layer: KeyLayer) -> [KeyLayout.Slot] {
                layout(field, layer).slots(
                    in: CGSize(width: width, height: 162), lineSpacing: 7, margin: 2, isSplit: true)
            }
            let (text, slots) = (halves(.text, .letters), halves(field, .letters))
            let isBesideReturn = { (slot: KeyLayout.Slot) in
                slot.frame.midX > width / 2 && slot.frame.minY > 121
            }
            #expect(
                slots.filter { !isBesideReturn($0) }.map(\.frame)
                    == text.filter { !isBesideReturn($0) }.map(\.frame))
            let (old, new) = (text.filter(isBesideReturn), slots.filter(isBesideReturn))
            #expect(names(new) == right)
            #expect(new.first?.frame.minX == old.first?.frame.minX && new.last?.frame == old.last?.frame)
            let letter = try #require(slots.first { $0.key == .character("q") }).frame.width
            #expect(new.allSatisfy { $0.frame.width > letter - 0.1 })
            #expect(Set(slots.map(\.place)).count == slots.count)
            // On 123 they are as ever, apart from the full stop of a web search.
            let (numbers, plain) = (halves(field, .numbers), halves(.text, .numbers))
            #expect((numbers.map(\.frame) == plain.map(\.frame)) == (field != .webSearch))
            #expect(Set(numbers.map(\.place)).count == numbers.count)
        }
    }
}

extension Key {
    /// The full stop of a web search is as wide as a letter, on Apple's keyboard too.
    fileprivate func isLetterWide(in field: FieldKind) -> Bool {
        field == .webSearch && self == .character(".")
    }
}
