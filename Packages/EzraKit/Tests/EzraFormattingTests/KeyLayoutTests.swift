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
        // The backtick is on no iPhone layer without a long press.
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

    /// Without a globe key, the space bar is in the middle. With one, both keys beside it are wide enough for a
    /// finger on the narrowest phone, and Return does not move.
    @Test(arguments: layers)
    func theBottomRowIsBalanced(layer: KeyLayer) throws {
        let size = CGSize(width: 320, height: 216)
        let plain = KeyLayout.qwerty(layer, showsGlobe: false).slots(in: size)
        let space = try #require(plain.first { $0.key == .space })
        #expect(abs(space.frame.midX - 160) < 0.01)

        let withGlobe = KeyLayout.qwerty(layer, showsGlobe: true).slots(in: size)
        let globe = try #require(withGlobe.firstIndex { $0.key == .globe })
        for slot in withGlobe[globe...].prefix(2) {
            #expect(slot.touchFrame.width >= 44, "\(slot.key)")
            #expect(slot.touchFrame.height >= 44, "\(slot.key)")
        }
        #expect(withGlobe.last?.frame == plain.last?.frame)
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
    @Test func startsWithCharacters() {
        #expect((1...16).allSatisfy { DeleteRepeat.count(tick: $0, before: "some words") == 1 })
    }

    @Test(arguments: [("one two", 3), ("one two  ", 5), ("one", 3), ("  ", 2), ("Hi 👩‍💻", 1), ("a\n", 2)])
    func thenDeletesWords(context: String, expected: Int) {
        #expect(DeleteRepeat.count(tick: 17, before: context) == expected)
        #expect(DeleteRepeat.count(tick: 18, before: context) == 0, "words are slower than characters")
        #expect(DeleteRepeat.count(tick: 19, before: context) == expected)
    }

    @Test(arguments: [nil, ""] as [String?])
    func deletesOneCharacterWhenNothingIsVisible(context: String?) {
        #expect(DeleteRepeat.count(tick: 30, before: context) == 1)
    }

    /// The finger already deleted one character when it landed.
    @Test(
        arguments: [
            ("one two", 2), ("one two ", 3), ("a", 0), ("", 0), (nil, 0), ("Hi 👩‍💻", 0),
        ] as [(String?, Int)])
    func aSwipeDeletesTheRestOfTheWord(context: String?, expected: Int) {
        #expect(DeleteRepeat.restOfWord(before: context, hadSelection: false) == expected)
    }

    @Test func aSwipeOnASelectionLeavesTheWordBeforeIt() {
        #expect(DeleteRepeat.restOfWord(before: "one two", hadSelection: true) == 0)
    }
}
