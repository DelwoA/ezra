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

    /// Catches a heart as the sign of a group that has no hearts, which is what Unicode's own order gives.
    @Test func theHeartLeadsToTheHearts() throws {
        let symbols = try #require(everything.groups.first { $0.group == .symbols }).emoji
        #expect(symbols.prefix(3).map(\.text) == ["❤️", "🩷", "🧡"])
        let animals = try #require(everything.groups.first { $0.group == .nature }).emoji
        #expect(animals.prefix(4).map(\.text) == ["🐵", "🙈", "🙉", "🙊"])
    }

    /// Catches groups under the wrong name, or in another order than the symbols that jump to them.
    @Test func eachGroupHoldsWhatItSays() {
        #expect(everything.groups.map(\.group) == EmojiGroup.allCases)
        let samples = zip(everything.groups, ["😀", "🐶", "🍎", "⚽", "🚗", "💡", "✅", "🏁"])
        for (group, sample) in samples {
            #expect(group.emoji.contains { $0.text == sample }, "\(sample) in \(group.group)")
        }
        // One group on the panel, and two in Unicode's list. Faces come first.
        let first = everything.groups[0].emoji.map(\.text)
        #expect(first.first == "😀" && first.contains("👋") && first.last == "🫆")
        #expect(EmojiPage.all.first == .frequent && EmojiPage.all.count == 9)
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

@Suite struct EmojiGridTests {
    private typealias Place = EmojiGrid.Place

    /// About as many as in the panel, with a group that does not fill its last column.
    private let grid = EmojiGrid.groups([32, 9, 40], rows: 4, height: 216)

    /// Catches emoji that are not where Apple's keyboard has them, as measured on an iPhone 12 Pro Max with iOS 27.3:
    /// pictures of 40.7 points, the first one 13 points from the edge, and 53.7 from one to the next.
    @Test func theEmojiAreWhereApplesKeyboardHasThem() {
        func pictureLeft(_ item: Int) -> CGFloat {
            grid.frame(of: Place(group: 0, item: item)).midX - 40.7 / 2
        }
        for (item, left) in [(0, 13), (4, 66.7), (8, 120.3), (28, 388.7)] as [(Int, CGFloat)] {
            #expect(abs(pictureLeft(item) - left) < 0.5, "\(item): \(pictureLeft(item))")
        }
        let column = (0..<4).map { grid.frame(of: Place(group: 0, item: $0)) }
        #expect(column.map(\.minY) == [0, 54, 108, 162])
        #expect(Set(column.map(\.minX)).count == 1, "they go down first, and then to the right")
    }

    /// Catches emoji that are too small for a finger, or that go on below the list, on a small iPhone and on its side.
    @Test(arguments: [(4, 216), (4, 210), (3, 118)] as [(Int, CGFloat)])
    func everyEmojiFitsAFinger(rows: Int, height: CGFloat) {
        let grid = EmojiGrid.groups([rows], rows: rows, height: height)
        let first = grid.frame(of: Place(group: 0))
        let last = grid.frame(of: Place(group: 0, item: rows - 1))
        #expect(first.width >= 44)
        // On its side there is not enough height for three rows of 44.
        #expect(first.height >= (rows == 4 ? 44 : 39))
        #expect(first.minY >= 0 && last.maxY <= height)
        #expect(grid.size.height == height, "or the list would also scroll up and down")
    }

    /// Catches two emoji in one place, which happens where a group does not fill its last column.
    @Test func noEmojiCoversAnother() {
        var seen: [CGRect] = []
        for group in grid.counts.indices {
            for item in 0..<grid.counts[group] {
                let frame = grid.frame(of: Place(group: group, item: item)).insetBy(dx: 0.01, dy: 0.01)
                #expect(!seen.contains { $0.intersects(frame) })
                seen.append(frame)
            }
            #expect(
                !seen.contains { $0.intersects(grid.strip(before: group)) }, "VoiceOver reads the name there")
        }
        #expect((seen.map(\.maxX).max() ?? 0) <= grid.size.width)
    }

    /// Catches holes at the edges while the list scrolls, and emoji that are drawn although nobody sees them, which
    /// costs memory that iOS keeps.
    @Test(arguments: [-50, 0, 6, 100, 440, 443, 600, 1000, 1100, 3000] as [CGFloat])
    func whatIsOnTheScreenIsDrawnAndNothingElse(left: CGFloat) {
        let screen = CGRect(x: left, y: 0, width: 428, height: 216)
        var expected: [[Int]] = []
        for group in grid.counts.indices {
            expected.append(
                (0..<grid.counts[group]).filter {
                    grid.frame(of: Place(group: group, item: $0)).intersects(screen)
                })
        }
        var found = grid.counts.map { _ in [Int]() }
        for part in grid.visible(from: screen.minX, to: screen.maxX) { found[part.group] = Array(part.items) }
        #expect(found == expected)
    }

    /// Catches a panel that shows other emoji after the phone has turned, where a column has three and not four.
    @Test func aPlaceSurvivesATurn() {
        let turned = EmojiGrid.groups(grid.counts, rows: 3, height: 118)
        for place in [Place(group: 0), Place(group: 1), Place(group: 2, item: 12)] {
            let offset = grid.offset(of: place, width: 100)
            #expect(grid.place(at: offset) == place)
            let onItsSide = turned.offset(of: place, width: 100)
            #expect(turned.place(at: onItsSide) == place, "12 begins a column in both")
        }
        // A finger can leave the list between two columns.
        #expect(grid.place(at: 53.67 * 2 + 20) == Place(group: 0, item: 8))
    }

    /// Catches a list that opens behind its end, or that ends the keyboard when it is empty or has no size yet.
    @Test func aPlaceIsNeverBehindTheEnd() {
        #expect(grid.offset(of: Place(group: 2, item: 39), width: 428) == grid.size.width - 428)
        #expect(grid.offset(of: Place(group: 0), width: 5000) == 0)
        #expect(grid.offset(of: Place(group: 7), width: 428) == 0)
        let empty = EmojiGrid()
        #expect(empty.place(at: 0) == Place(group: 0) && empty.size.width == 0)
        #expect(empty.visible(from: 0, to: 428).isEmpty)
        #expect(EmojiGrid.groups([0], rows: 4, height: 0).place(at: 0) == Place(group: 0))
    }

    /// Catches a symbol that lights up for the group before or after the one on screen.
    @Test func theGroupInFrontFollowsTheScrolling() {
        // The first group has 8 columns: 8 * 53.67 + 13.
        for (offset, expected) in [(-20, 0), (0, 0), (412, 0), (413, 1), (600, 2)] as [(CGFloat, Int)] {
            #expect(grid.group(at: offset) == expected, "\(offset)")
        }
    }

    /// Catches a row of results that looks complete although it goes on, emoji too narrow for a finger there, and
    /// emoji that are not 56 points apart as Apple's are. The widths are those of the iPhones, and of the row beside
    /// the field.
    @Test(arguments: [320, 375, 390, 393, 402, 414, 420, 428, 430, 440, 593] as [CGFloat])
    func aRowThatGoesOnShowsHalfAnEmoji(width: CGFloat) {
        let grid = EmojiGrid.row(of: 60, in: CGSize(width: width, height: 48))
        let first = grid.frame(of: Place(group: 0))
        #expect((51...61).contains(first.width) && first.height == 48)
        let last = ((width - first.minX) / first.width).truncatingRemainder(dividingBy: 1)
        #expect(abs(last - 0.5) < 0.01, "\(last)")
    }
}

@Suite struct EmojiLayoutTests {
    /// Catches parts that cover each other or leave a gap, symbols and a field that are too low for a finger, and rows
    /// that are not as high as Apple's. The heights are those of the keyboard, and of a row of its keys.
    @Test(
        arguments: [
            (CGSize(width: 428, height: 318), true, 56, 54),
            (CGSize(width: 375, height: 310), true, 54, 52.5),
            (CGSize(width: 692, height: 206), false, 40.5, 39),
        ] as [(CGSize, Bool, CGFloat, CGFloat)])
    func thePartsOfThePanelFillIt(size: CGSize, isUpright: Bool, keyRow: CGFloat, emoji: CGFloat) {
        let parts = EmojiLayout.panel(in: size, isUpright: isUpright, keyRow: keyRow)
        #expect(parts.field.minY == 0 && parts.field.height >= 44)
        #expect(parts.list.minY == parts.field.maxY && parts.bottom.minY == parts.list.maxY)
        #expect(parts.bottom.maxY == size.height && parts.bottom.height >= 44)
        #expect(parts.list.height / CGFloat(EmojiLayout.rows(isUpright: isUpright)) >= emoji)
    }

    /// Catches a negative size, which ends the keyboard, before the panel has one and while the phone turns.
    @Test(arguments: [true, false])
    func aPanelThatIsTooLowHasNoList(isUpright: Bool) {
        let parts = EmojiLayout.panel(in: .zero, isUpright: isUpright, keyRow: 0)
        #expect(parts.list.height == 0)
        #expect(EmojiLayout.search(in: .zero, isUpright: isUpright).row.size == .zero)
    }

    /// Catches a field that covers the results or is too small for a finger and a few letters. Upright, it must not
    /// move when the search opens.
    @Test(
        arguments: [(320, 94, true), (428, 94, true), (578, 44, false), (692, 44, false)]
            as [(CGFloat, CGFloat, Bool)])
    func theFieldAndTheResultsHaveRoom(width: CGFloat, height: CGFloat, isUpright: Bool) {
        let size = CGSize(width: width, height: height)
        let parts = EmojiLayout.search(in: size, isUpright: isUpright)
        #expect(parts.field.height >= 44 && parts.field.width >= 200)
        #expect(parts.row.height >= 44 && parts.row.width >= 300)
        #expect(!parts.field.intersects(parts.row))
        #expect(CGRect(origin: .zero, size: size).contains(parts.field.union(parts.row)))
        if isUpright {
            #expect(parts.field == EmojiLayout.panel(in: size, isUpright: true, keyRow: 56).field)
        }
    }
}

@Suite struct EmojiMemoryTests {
    private var memory = EmojiMemory()

    private mutating func use(_ texts: String...) throws {
        for text in texts { memory.use(text, of: try emoji(text)) }
    }

    private func page(_ count: Int = 100, of list: EmojiList = everything) -> [String] {
        memory.frequent(in: list).prefix(count).map(\.text)
    }

    /// Catches a favourite that a few new ones push back or out, which is what happened when only the last use counted.
    @Test mutating func aFavouriteStaysInFront() throws {
        for _ in 0..<5 { try use("🍕") }
        let others = everything.groups[1].emoji.prefix(EmojiMemory.frequentLimit)
        for emoji in others { memory.use(emoji.text, of: emoji) }
        #expect(page(1) == ["🍕"])
        #expect(page().count == EmojiMemory.frequentLimit)
        // Of those that were used once, the last one comes first.
        #expect(page(2)[1] == others.last?.text)
    }

    /// Catches a page that never changes again: something that was used a lot once, and not since.
    @Test mutating func anOldFavouriteGoesBack() throws {
        for _ in 0..<30 { try use("🍕") }
        // Fewer times than that, but later.
        for _ in 0..<20 { try use("🚀", "🐶") }
        #expect(page(3) == ["🐶", "🚀", "🍕"])
    }

    /// Catches a new emoji that is thrown away at once, because all others have more points.
    @Test mutating func aNewOneAlwaysFindsAPlace() throws {
        let others = everything.groups[1].emoji.prefix(EmojiMemory.frequentLimit)
        for _ in 0..<3 { for emoji in others { memory.use(emoji.text, of: emoji) } }
        try use("🍕")
        #expect(page().contains("🍕"))
    }

    /// Catches an empty page before the first use, and a well known emoji that is there twice once it was used.
    @Test mutating func wellKnownOnesFillThePage() throws {
        #expect(memory.isEmpty)
        #expect(page(4) == ["❤️", "😂", "👍", "🙏"])
        try use("🔥", "🍕")
        #expect(!memory.isEmpty)
        #expect(page(5) == ["🍕", "🔥", "❤️", "😂", "👍"])
        #expect(page().count == EmojiMemory.frequentLimit)
        #expect(Set(page()).count == EmojiMemory.frequentLimit)
    }

    /// Catches a history of everything that was typed. docs/PRIVACY.md promises these two numbers.
    @Test mutating func onlyAFewAreKept() throws {
        for emoji in everything.groups[2].emoji { memory.use(emoji.text, of: emoji) }
        #expect(memory.used.count == 32)

        let toned = everything.groups[0].emoji.filter(\.takesTone).prefix(100)
        for emoji in toned { memory.use(emoji.variants[5], of: emoji) }
        let kept = toned.filter { memory.text(of: $0) != $0.text }
        #expect(kept.map(\.text) == toned.suffix(60).map(\.text), "the oldest choice goes first")
    }

    /// Catches an update that forgets what the last build has stored: the last ones used, the newest first.
    @Test func whatBuild6StoredIsStillRead() throws {
        let old = #"{"recent":["🚀","🍕","👍"],"tones":[{"emoji":"👍","toned":"👍🏽"}]}"#
        var memory = EmojiMemory(data: Data(old.utf8))
        #expect(memory.used == ["🚀", "🍕", "👍"])
        #expect(memory.text(of: try emoji("👍")) == "👍🏽")
        // One use more counts.
        memory.use("👍🏽", of: try emoji("👍"))
        #expect(memory.used == ["👍", "🚀", "🍕"])
        #expect(EmojiMemory(data: memory.data) == memory)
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
        #expect(page(2) == ["👍", "❤️"])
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

    /// Catches an empty box on the first page: a backup of a newer iPhone, on an iOS that draws less.
    @Test mutating func anOlderIOSShowsOnlyWhatItDraws() throws {
        try use("🫩", "🍕")
        memory.use("👯🏽", of: try emoji("👯"))
        #expect(page(of: older) == ["👯", "🍕"] + EmojiWords.wellKnownOnes.prefix(30))
        #expect(memory.text(of: try emoji("👯", in: older)) == "👯")
    }

    /// Catches an emoji that a pressed shift turns into something else.
    @Test func shiftLeavesEveryEmojiAlone() {
        for emoji in everything.groups.flatMap(\.emoji) {
            #expect(ShiftState.Mode.locked.apply(to: emoji.text) == emoji.text)
        }
    }
}
