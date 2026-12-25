import CoreGraphics
import Foundation
import Testing

@testable import EzraFormatting

/// Every emoji of the list, as on an iOS that draws all of them.
private let everything = EmojiList { _ in true }
/// As on iOS 18.0: people with bunny ears are only yellow there, and what came later is missing.
private let older = EmojiList { ["👯", "👯‍♂️", "👯‍♀️", "🤼", "🤼‍♂️", "🤼‍♀️", "🇹🇼"].contains($0) }

private func emoji(_ text: String, in list: EmojiList = everything) throws -> Emoji {
    try #require(list.emoji(for: [text]).first, "\(text) is not in the list")
}

@Suite struct EmojiListTests {
    /// Catches a mark of the data that stays on an emoji and would be typed with it, two emoji in one, and one that
    /// is there twice. The number is the one that Unicode gives for version 18.0 without skin tones.
    @Test func everyEntryIsOneEmoji() {
        let all = everything.groups.flatMap(\.emoji)
        #expect(all.count == 1923)
        #expect(Set(all.map(\.text)).count == all.count)
        for emoji in all { #expect(emoji.text.count == 1, "\(emoji.text)") }
        #expect(all.filter(\.takesTone).count == 332)
    }

    /// Catches groups under the wrong name, or in another order than the symbols that jump to them.
    @Test func eachGroupHoldsWhatItSays() {
        #expect(everything.groups.map(\.group) == EmojiGroup.allCases)
        let samples = zip(everything.groups, ["😀", "👋", "🐶", "🍎", "⚽", "🚗", "💡", "❤️", "🏁"])
        for (group, sample) in samples where sample != "❤️" {
            #expect(group.emoji.contains { $0.text == sample }, "\(sample) in \(group.group)")
        }
        #expect(everything.groups[7].emoji.contains { $0.text == "✅" })
    }

    /// Catches a tone in the wrong place. iOS would draw a square of colour behind the emoji, or two people of whom
    /// one stays yellow.
    @Test(
        arguments: [
            ("👍", "👍🏽"), ("☝️", "☝🏽"), ("👩‍💻", "👩🏽‍💻"), ("🕵️‍♂️", "🕵🏽‍♂️"), ("🏃‍♀️‍➡️", "🏃🏽‍♀️‍➡️"),
            ("🤝", "🤝🏽"), ("👫", "👫🏽"), ("🧑‍🤝‍🧑", "🧑🏽‍🤝‍🧑🏽"), ("👩‍❤️‍👨", "👩🏽‍❤️‍👨🏽"),
            ("👨‍❤️‍💋‍👨", "👨🏽‍❤️‍💋‍👨🏽"),
        ])
    func aToneIsWhereUnicodeHasIt(text: String, medium: String) throws {
        let variants = try emoji(text).variants
        #expect(variants[0] == text)
        #expect(Array(variants[3].unicodeScalars) == Array(medium.unicodeScalars))
    }

    /// Catches a tone that falls apart into two characters, for any emoji of the list.
    @Test func everyToneIsOneEmoji() {
        for emoji in everything.groups.flatMap(\.emoji) where emoji.takesTone {
            #expect(Set(emoji.variants).count == 6, "\(emoji.text)")
            #expect(emoji.variants.allSatisfy { $0.count == 1 }, "\(emoji.text)")
        }
    }

    /// Catches an empty box on an older iOS: an emoji that it cannot draw, and tones that came later than the emoji.
    @Test func whatIOSCannotDrawIsLeftOut() throws {
        for new in ["🫫", "🫩", "🧑‍🩰", "🇨🇶"] { #expect(older.emoji(for: [new]).isEmpty, "\(new)") }
        // Versions 16, 17 and 18 of Unicode's list.
        #expect(older.groups.flatMap(\.emoji).count == 1923 - (8 + 8 + 9))
        #expect(try emoji("👍", in: older).takesTone)
        #expect(try emoji("👯", in: older).variants == ["👯"])
        #expect(try emoji("👯").takesTone)
    }

    /// Catches a panel that opens late because iOS is asked about all 1,923.
    @Test func iOSIsAskedOnlyAboutTheNewOnes() {
        var asked = 0
        _ = EmojiList { _ in
            asked += 1
            return true
        }
        #expect((25...100).contains(asked), "\(asked)")
    }
}

@Suite struct EmojiLayoutTests {
    /// Catches emoji that are too narrow for a finger, and a row that wastes a whole one.
    @Test(arguments: [306, 361, 376, 388, 414, 426, 653, 942] as [CGFloat])
    func everyEmojiIsAsWideAsAFinger(width: CGFloat) {
        let columns = CGFloat(EmojiLayout.columns(in: width))
        #expect(width / columns >= 44)
        #expect(width / (columns + 1) < 44)
    }

    /// Catches a division by zero before the panel has a size.
    @Test func thereIsAlwaysAColumn() {
        #expect(EmojiLayout.columns(in: 0) == 1)
    }

    /// Catches a row of results that looks complete although it goes on, and emoji too narrow for a finger there.
    @Test(arguments: [306, 361, 376, 414, 426, 580] as [CGFloat])
    func aRowThatGoesOnShowsHalfAnEmoji(width: CGFloat) {
        let item = EmojiLayout.widthWithMore(in: width)
        #expect(item >= 44)
        let last = (width / item).truncatingRemainder(dividingBy: 1)
        #expect((0.3...0.75).contains(last), "\(last)")
    }

    /// Catches a field or a cross that is too low for a finger, and a field that covers the emoji.
    @Test(
        arguments: [
            (CGSize(width: 320, height: 94), 46), (CGSize(width: 428, height: 94), 46),
            (CGSize(width: 568, height: 44), 0), (CGSize(width: 692, height: 44), 0),
        ] as [(CGSize, CGFloat)])
    func theFieldAndTheRowHaveRoom(size: CGSize, fieldHeight: CGFloat) {
        let head = EmojiLayout.head(in: size, fieldHeight: fieldHeight, rowHeight: 41)
        #expect(head.field.height >= 44)
        // Enough for a few letters between the magnifier and the cross.
        #expect(head.field.width >= 200)
        #expect(!head.field.intersects(head.row))
        #expect(head.row.height >= 37)
        #expect(EmojiLayout.columns(in: head.row.width) >= 6)
        #expect(CGRect(origin: .zero, size: size).contains(head.field.union(head.row)))
        // As high above the keys as in the bar that is there otherwise, however the phone is held.
        #expect(size.height - head.row.maxY == 4)
    }

    /// Catches a negative size, which ends the keyboard, before the panel has one.
    @Test(arguments: [0, 46] as [CGFloat])
    func aHeadWithoutASizeIsEmpty(fieldHeight: CGFloat) {
        let head = EmojiLayout.head(in: .zero, fieldHeight: fieldHeight, rowHeight: 41)
        #expect(head.row.size == .zero)
        #expect(head.field.width == 0)
    }

    /// Catches a symbol that lights up for the group above or below the one on screen, and the last one, which may
    /// never reach the top.
    @Test(arguments: [(-20, 0), (0, 0), (469, 0), (470, 1), (1000, 1), (1970, 2)] as [(CGFloat, Int)])
    func theGroupInFrontFollowsTheScrolling(offset: CGFloat, expected: Int) {
        let starts: [CGFloat] = [0, 500, 2000]
        #expect(EmojiLayout.group(at: offset, starts: starts, isAtEnd: false) == expected)
        #expect(EmojiLayout.group(at: offset, starts: starts, isAtEnd: true) == 2)
        #expect(EmojiLayout.group(at: offset, starts: [], isAtEnd: true) == 0)
    }
}

@Suite struct EmojiMemoryTests {
    private var memory = EmojiMemory()

    private mutating func use(_ texts: String...) throws {
        for text in texts { memory.use(text, of: try emoji(text)) }
    }

    private func row(_ count: Int, of list: EmojiList = everything) -> [String] {
        memory.firstRow(of: list, count: count).map(\.text)
    }

    /// Catches an emoji that is there twice, and a row in the order of the first use.
    @Test mutating func theLastOneComesFirst() throws {
        try use("🍕", "🚀", "🍕")
        #expect(row(3) == ["🍕", "🚀", "👍"])
    }

    /// Catches an empty row before the first use, and a popular emoji that shows twice once it was used.
    @Test mutating func popularOnesFillTheRow() throws {
        #expect(row(8) == ["👍", "❤️", "😂", "🙏", "🎉", "😊", "🔥", "👀"])
        try use("🔥")
        #expect(row(8) == ["🔥", "👍", "❤️", "😂", "🙏", "🎉", "😊", "👀"])
        #expect(row(40).count == EmojiMemory.popular.count)
    }

    /// Catches a history of everything that was typed. docs/PRIVACY.md promises these two numbers.
    @Test mutating func onlyAFewAreKept() throws {
        // None of the popular ones is food.
        let food = everything.groups[3].emoji
        for emoji in food { memory.use(emoji.text, of: emoji) }
        #expect(row(100) == food.suffix(24).reversed().map(\.text) + EmojiMemory.popular)

        let toned = everything.groups[1].emoji.filter(\.takesTone).prefix(100)
        for emoji in toned { memory.use(emoji.variants[5], of: emoji) }
        let kept = toned.filter { memory.text(of: $0) != $0.text }
        #expect(kept.map(\.text) == toned.suffix(60).map(\.text), "the oldest choice goes first")
    }

    /// Catches a tone that is forgotten, that colours other hands too, that cannot be taken back, or that makes a
    /// second recent emoji.
    @Test mutating func aToneStaysWithItsEmoji() throws {
        let thumb = try emoji("👍")
        memory.use("👍🏾", of: thumb)
        #expect(memory.text(of: thumb) == "👍🏾")
        #expect(memory.text(of: try emoji("👋")) == "👋")
        memory.use("👍🏻", of: thumb)
        #expect(memory.text(of: thumb) == "👍🏻")
        #expect(row(2) == ["👍", "❤️"])
        memory.use("👍", of: thumb)
        #expect(memory.text(of: thumb) == "👍")
    }

    /// Catches a menu that starts with yellow although a tap types another tone, and one without a way back.
    @Test mutating func theMenuStartsWithWhatATapTypes() throws {
        let thumb = try emoji("👍")
        #expect(memory.menu(for: thumb) == KeyMenu(plain: "👍", others: ["👍🏻", "👍🏼", "👍🏽", "👍🏾", "👍🏿"]))
        memory.use("👍🏽", of: thumb)
        #expect(memory.menu(for: thumb) == KeyMenu(plain: "👍🏽", others: ["👍", "👍🏻", "👍🏼", "👍🏾", "👍🏿"]))
        #expect(memory.menu(for: try emoji("🍕")) == nil)
    }

    /// Catches a panel that forgets everything when iOS ends the keyboard, and one that fails on data it cannot read.
    @Test mutating func itSurvivesTheKeyboard() throws {
        try use("🍕")
        memory.use("👍🏿", of: try emoji("👍"))
        #expect(EmojiMemory(data: memory.data) == memory)
        #expect(EmojiMemory(data: nil) == EmojiMemory())
        #expect(EmojiMemory(data: Data("other".utf8)) == EmojiMemory())
    }

    /// Catches an empty box in the first row: a backup of a newer iPhone, on an iOS that draws less.
    @Test mutating func anOlderIOSShowsOnlyWhatItDraws() throws {
        try use("🫩", "🍕")
        memory.use("👯🏽", of: try emoji("👯"))
        #expect(row(3, of: older) == ["👯", "🍕", "👍"])
        #expect(memory.text(of: try emoji("👯", in: older)) == "👯")
    }

    /// Catches an emoji that a pressed shift turns into something else.
    @Test func shiftLeavesEveryEmojiAlone() {
        for emoji in everything.groups.flatMap(\.emoji) {
            #expect(ShiftState.Mode.locked.apply(to: emoji.text) == emoji.text)
        }
    }
}
