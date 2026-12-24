import CoreGraphics
import Testing

@testable import EzraFormatting

/// The keys in two halves, as they are with the phone on its side.
@Suite struct SplitKeysTests {
    /// How wide iOS makes the keyboard's view: measured on an iPhone 12 Pro Max, the same for one with a home button,
    /// and assumed for two smaller ones without.
    private static let widths: [CGFloat] = [692, 667, 618, 578]
    private static let layers: [KeyLayer] = [.letters, .numbers, .symbols]
    private static let rowHeight: CGFloat = 40.5

    private static var layouts: [KeyLayout] {
        layers.flatMap { [.qwerty($0, showsGlobe: true), .qwerty($0, showsGlobe: false)] }
    }

    private func slots(
        _ layer: KeyLayer = .letters, showsGlobe: Bool = false, width: CGFloat = 692
    ) -> [KeyLayout.Slot] { Self.slots(of: .qwerty(layer, showsGlobe: showsGlobe), width: width) }

    private static func slots(of layout: KeyLayout, width: CGFloat) -> [KeyLayout.Slot] {
        layout.slots(
            in: CGSize(width: width, height: 4 * rowHeight), lineSpacing: 7, margin: 2, isSplit: true)
    }

    /// The keys of each half, row by row from the top and from left to right.
    private static func halves(
        of slots: [KeyLayout.Slot], width: CGFloat
    ) -> [(left: [KeyLayout.Slot], right: [KeyLayout.Slot])] {
        (0..<4).map { row in
            let slots = slots.filter { Int($0.frame.midY / rowHeight) == row }
                .sorted { $0.frame.minX < $1.frame.minX }
            return (slots.filter { $0.frame.midX < width / 2 }, slots.filter { $0.frame.midX > width / 2 })
        }
    }

    private func name(_ slots: [KeyLayout.Slot]) -> String {
        slots.map { slot in
            switch slot.key {
            case .character(let text): text
            case .shift: "shift"
            case .delete: "delete"
            case .space: "space"
            case .enter: "return"
            case .globe: "globe"
            case .layer(.letters): "ABC"
            case .layer(.numbers): "123"
            case .layer(.symbols): "#+="
            case .layer(.emoji): "emoji"
            }
        }.joined(separator: " ")
    }

    // MARK: Which key is where

    private static let design: [(layer: KeyLayer, rows: [String])] = [
        (
            .letters,
            ["q w e r t | y u i o p", "a s d f g | g h j k l", "shift z x c v | v b n m delete", "123"]
        ),
        (
            .numbers,
            ["1 2 3 4 5 | 6 7 8 9 0", "- / : ; ( | ) $ & @ \"", "#+= . , ? ! | ' % + = delete", "ABC"]
        ),
        (
            .symbols,
            ["[ ] { } # | % ^ * + =", "_ \\ | ~ < | > € £ ¥ •", "123 . , ? ! | ' ° … § delete", "ABC"]
        ),
    ]

    /// Catches a letter in the wrong place or on the wrong side, and a globe that is there without need or missing.
    @Test(arguments: widths)
    func everyKeyIsWhereTheDesignHasIt(width: CGFloat) {
        for (layer, rows) in Self.design {
            for showsGlobe in [false, true] {
                let halves = Self.halves(
                    of: slots(layer, showsGlobe: showsGlobe, width: width), width: width)
                let last = (showsGlobe ? "globe " : "") + "\(rows[3]) emoji space | space return"
                #expect(halves.map { "\(name($0.left)) | \(name($0.right))" } == rows.dropLast() + [last])
            }
        }
    }

    /// VoiceOver goes through the keys in the order of the slots. Catches one that reads one half after the other.
    @Test func theyAreReadRowByRowAcrossTheGap() {
        for layout in Self.layouts {
            let slots = Self.slots(of: layout, width: 692)
            let sorted = Self.halves(of: slots, width: 692).flatMap { $0.left + $0.right }
            #expect(slots.map(\.place) == sorted.map(\.place))
        }
    }

    /// Catches a character that nobody can type any more while the phone is on its side.
    @Test func nothingIsLostAgainstTheUndividedKeys() {
        for showsGlobe in [false, true] {
            for layer in Self.layers {
                let undivided = KeyLayout.qwerty(layer, showsGlobe: showsGlobe).keys
                #expect(Set(undivided).isSubset(of: slots(layer, showsGlobe: showsGlobe).map(\.key)))
            }
        }
    }

    /// Catches two keys that light up together, a twin that nobody has planned, and a twin that opens a Row.
    @Test func twinsHaveAPlaceEach() {
        for layout in Self.layouts {
            let slots = Self.slots(of: layout, width: 692)
            #expect(Set(slots.map(\.place)).count == slots.count)
            let isLetters = layout.keys.contains(.shift)
            #expect(
                slots.filter(\.place.isSecond).map(\.key)
                    == (isLetters ? [.character("g"), .character("v")] : []) + [.space])
            // The second one is on the right, where the UI tests look for it.
            #expect(slots.filter(\.place.isSecond).allSatisfy { $0.frame.minX > 346 })
            // When the keys move under an open Row, the finger goes on as one on the first twin, whichever it held.
            #expect(slots.filter(\.place.isSecond).allSatisfy { layout.menu(for: $0.key) == nil })
        }
        // One of each, so the first is the only one.
        let undivided = KeyLayout.qwerty(.letters, showsGlobe: true).slots(
            in: CGSize(width: 390, height: 216))
        #expect(undivided.allSatisfy { !$0.place.isSecond })
    }

    // MARK: Sizes

    /// Catches a change to the widths that were chosen, on the three screens the design was drawn for.
    @Test(
        arguments: [
            (692, false, [46.8, 87.3, 50.8, 205.4, 205.4, 107.6], [166, 125, 85, 44]),
            (618, false, [39.9, 80.4, 47.3, 177.4, 177.4, 100.6], [161.5, 121, 80.5, 40]),
            (667, true, [44.5, 85.0, 47.9, 145.4, 195.9, 105.2], [164.2, 123.7, 83.2, 42.7]),
        ] as [(CGFloat, Bool, [CGFloat], [CGFloat])])
    func theyAreAsWideAsTheDesignHasThem(
        width: CGFloat, showsGlobe: Bool, sizes: [CGFloat], gaps: [CGFloat]
    ) throws {
        for layer in Self.layers {
            let slots = slots(layer, showsGlobe: showsGlobe, width: width)
            let halves = Self.halves(of: slots, width: width)
            func expect(_ slots: [KeyLayout.Slot], _ size: CGFloat) {
                #expect(!slots.isEmpty)
                for slot in slots { #expect(abs(slot.frame.width - size) < 0.1, "\(slot.key)") }
            }
            expect(slots.filter { $0.key.isCharacter }, sizes[0])
            expect([halves[2].left[0], halves[2].right[4]], sizes[1])
            expect(halves[3].left.dropLast(), sizes[2])
            expect([halves[3].left.last].compactMap(\.self), sizes[3])
            expect([halves[3].right[0]], sizes[4])
            expect([halves[3].right[1]], sizes[5])
            for (row, gap) in zip(halves, gaps) {
                let (left, right) = (try #require(row.left.last), try #require(row.right.first))
                #expect(abs(right.frame.minX - left.frame.maxX - gap) < 0.55)
            }
            for (index, row) in halves.enumerated() {
                for slot in row.left + row.right {
                    #expect(
                        slot.frame.minY == CGFloat(index) * Self.rowHeight + 3.5 && slot.frame.height == 33.5)
                }
            }
        }
    }

    /// The V: catches a gap that is as wide in every row, steps that are not even, and halves that differ.
    @Test(arguments: widths)
    func eachRowStartsAStepFurtherIn(width: CGFloat) throws {
        for layout in Self.layouts {
            let halves = Self.halves(of: Self.slots(of: layout, width: width), width: width)
            let edges = try halves.map { row in
                let (left, right) = (try #require(row.left.last), try #require(row.right.first))
                #expect(abs(left.frame.maxX - (width - right.frame.minX)) < 0.01, "the gap is in the middle")
                return left.frame.maxX
            }
            for (upper, lower) in zip(edges, edges.dropFirst()) { #expect(abs(lower - upper - 20.25) < 0.01) }
            #expect(edges[3] < width / 2 - 10, "it stays open to the last row")
            // Q, A and Z, and the space bar below them, each start a step after the row above.
            let starts = [halves[0].left[0], halves[1].left[0], halves[2].left[1]].map(\.frame.minX)
            #expect(abs(starts[1] - starts[0] - 20.25) < 0.01)
            let unit = halves[0].left[1].frame.minX - halves[0].left[0].frame.minX
            #expect(abs(starts[2] - starts[1] - 20.25 - unit) < 0.01, "beside shift")
            // The outer edge of shift, delete and the last row stays upright.
            for slot in [halves[0].left[0], halves[2].left[0], halves[3].left[0]] {
                #expect(abs(slot.frame.minX - 5) < 0.01)
            }
            for slot in [halves[0].right[4], halves[2].right[4], halves[3].right[1]] {
                #expect(abs(slot.frame.maxX - (width - 5)) < 0.01)
            }
        }
    }

    /// Catches keys that touch or cover each other, and one that iOS would cut off.
    @Test(arguments: widths)
    func noTwoKeysOverlap(width: CGFloat) {
        for layout in Self.layouts {
            let slots = Self.slots(of: layout, width: width)
            let view = CGRect(x: 0, y: 0, width: width, height: 4 * Self.rowHeight)
            for (index, slot) in slots.enumerated() {
                #expect(view.contains(slot.frame) && slot.touchFrame.contains(slot.frame), "\(slot.place)")
                for other in slots.dropFirst(index + 1) {
                    // 6 points between two keys of a row, and 7 between two rows.
                    #expect(
                        !slot.frame.insetBy(dx: -2.9, dy: -3.4).intersects(
                            other.frame.insetBy(dx: -2.9, dy: -3.4)), "\(slot.place) and \(other.place)")
                }
            }
        }
    }

    // MARK: Touches

    /// Catches a point where a finger does nothing, or where it is not clear which key it meant. Also right on the edges
    /// and in the middle, where a rounding error could leave a crack.
    @Test(arguments: widths + [692 + 1 / 3])
    func everyPointBelongsToOneKey(width: CGFloat) {
        for layout in Self.layouts {
            let slots = Self.slots(of: layout, width: width)
            let edges = slots.flatMap {
                [$0.touchFrame.minX, $0.touchFrame.maxX, $0.frame.minX, $0.frame.maxX]
            }
            let columns = Array(stride(from: 0, to: width - 0.5, by: 3.7)) + edges.filter { $0 < width - 0.5 }
            for x in columns + [width / 2, width - 0.5] {
                for y in Array(stride(from: 0, to: 4 * Self.rowHeight, by: 4.05)) + [40.5, 81, 121.5, 161.5] {
                    let hits = slots.filter { $0.touchFrame.contains(CGPoint(x: x, y: y)) }
                    #expect(hits.count == 1, "\(hits.map(\.place)) at \(x), \(y)")
                }
            }
        }
    }

    /// The gap belongs to the two keys beside it, half each, and the indents to A and L.
    @Test(arguments: widths)
    func theGapAndTheIndentsBelongToTheKeysBesideThem(width: CGFloat) {
        let slots = slots(width: width)
        func hit(_ x: CGFloat, row: CGFloat) -> KeyLayout.Place? {
            slots.first { $0.touchFrame.contains(CGPoint(x: x, y: (row + 0.5) * Self.rowHeight)) }?.place
        }
        let inner: [(Key, Key)] = [
            (.character("t"), .character("y")), (.character("g"), .character("g")),
            (.character("v"), .character("v")), (.space, .space),
        ]
        for (row, keys) in inner.enumerated() {
            #expect(hit(width / 2 - 0.5, row: CGFloat(row)) == .init(keys.0))
            #expect(hit(width / 2 + 0.5, row: CGFloat(row)) == .init(keys.1, isSecond: row > 0))
        }
        #expect(hit(0, row: 1) == .init(.character("a")))
        #expect(hit(width - 0.5, row: 1) == .init(.character("l")))
    }

    /// Catches a key that is narrower than on an upright iPhone of the same kind, and one of the last row that is too
    /// narrow for a finger.
    @Test(arguments: widths)
    func theyFitFingers(width: CGFloat) {
        for layout in Self.layouts {
            for slot in Self.slots(of: layout, width: width) {
                #expect(slot.touchFrame.height == Self.rowHeight)
                #expect(slot.touchFrame.width >= (slot.key.isCharacter ? 42 : 44), "\(slot.place)")
            }
        }
    }

    // MARK: Above a key

    /// Catches a letter above the finger that iOS cuts off at an edge, or that is not above its key, at the gap or at an
    /// outer edge.
    @Test(arguments: widths)
    func theLetterAboveAFingerStaysInTheKeyboard(width: CGFloat) {
        for slot in slots(width: width) where slot.key.isCharacter {
            let popup = KeyLayout.popupFrame(
                above: slot.frame, size: CGSize(width: 50, height: 46), width: width)
            #expect(popup.minX >= 2 && popup.maxX <= width - 2, "\(slot.place)")
            // The bar above the keys is 44 points high, and the popup may cover it.
            #expect(popup.minY >= -44, "\(slot.place)")
            #expect(popup.minX <= slot.frame.minX && popup.maxX >= slot.frame.maxX, "\(slot.place)")
            #expect(popup.maxY == slot.frame.minY + 1, "\(slot.place)")
        }
        // Upright, the outer letters are so narrow that it has to move in.
        let edges = [CGRect(x: 3, y: 6, width: 33, height: 42), CGRect(x: 354, y: 6, width: 33, height: 42)]
            .map { KeyLayout.popupFrame(above: $0, size: CGSize(width: 50, height: 52), width: 390) }
        #expect(edges.map(\.minX) == [2, 338])
    }

    /// Catches a bar that iOS cuts off, whose shadow ends at an edge, that covers its key, or in which the plain letter
    /// is not above the finger. Y stands at the gap, A and L at the outer edges.
    @Test(arguments: widths)
    func theBarAboveAHeldKeyStaysInTheKeyboard(width: CGFloat) throws {
        let layout = KeyLayout.qwerty(.letters, showsGlobe: true)
        var held: Set<Key> = []
        for slot in Self.slots(of: layout, width: width) {
            guard let menu = layout.menu(for: slot.key) else { continue }
            held.insert(slot.key)
            let key = slot.frame.offsetBy(dx: 0, dy: 44)
            let row = HoldRow(
                count: menu.count, above: key, width: width, sideMargin: 20,
                itemSize: CGSize(width: 42, height: 44))
            #expect(row.frame.minX >= 19.99 && row.frame.maxX <= width - 19.99, "\(slot.key)")
            #expect(row.frame.minY >= 2 && row.frame.maxY <= key.minY, "\(slot.key)")
            #expect(row.itemWidth == 42, "\(slot.key)")
            let item = row.itemFrame(row.itemAboveKey).offsetBy(dx: row.frame.minX, dy: 0)
            #expect(item.minX <= key.midX && key.midX < item.maxX, "\(slot.key)")
        }
        #expect(held.isSuperset(of: [.character("y"), .character("a"), .character("l"), .layer(.numbers)]))
    }

    // MARK: Undivided

    /// While the phone turns, the view is as narrow as an upright phone for a moment. Catches keys of 18 points then, and
    /// keys of a negative width. The row below the emoji has nothing to divide.
    @Test func whatIsTooNarrowOrHasOneRowStaysInOnePiece() {
        func isDivided(_ layout: KeyLayout, _ size: CGSize) -> Bool {
            let split = layout.slots(in: size, isSplit: true)
            let whole = layout.slots(in: size)
            #expect(split.allSatisfy { $0.frame.width > 20 }, "\(size)")
            return split.map(\.frame) != whole.map(\.frame)
        }
        for width in [320, 390, 440] as [CGFloat] {
            for layout in Self.layouts { #expect(!isDivided(layout, CGSize(width: width, height: 162))) }
        }
        for layout in Self.layouts { #expect(isDivided(layout, CGSize(width: 568, height: 162))) }
        #expect(!isDivided(.qwerty(.emoji, showsGlobe: true), CGSize(width: 692, height: 40.5)))
    }
}

extension Key {
    fileprivate var isCharacter: Bool { if case .character = self { true } else { false } }
}
