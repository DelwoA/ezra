import CoreGraphics
import Testing

@testable import EzraFormatting

@Suite struct StoppedSheetLayoutTests {
    typealias Layout = StoppedSheetLayout

    /// From the smallest iPhone to the largest, and one on its side. With and without iOS's own globe.
    static let sizes = [
        CGSize(width: 320, height: 264), CGSize(width: 375, height: 264), CGSize(width: 428, height: 264),
        CGSize(width: 440, height: 264), CGSize(width: 568, height: 206), CGSize(width: 692, height: 206),
    ]
    /// The usual text size, and the largest one that the sheet follows.
    static let heights = [
        Layout.Heights(title: 30, fact: 21, factLine: 21, introduction: nil, word: 23),
        Layout.Heights(title: 30, fact: 42, factLine: 21, introduction: 17, word: 23),
        Layout.Heights(title: 36, fact: 24, factLine: 24, introduction: nil, word: 26),
        Layout.Heights(title: 36, fact: 48, factLine: 24, introduction: 20, word: 26),
    ]

    // Bug: a button that is cut off, too small for a finger, or under another one.
    @Test(arguments: sizes, Layout.Row.allCases)
    func everyButtonIsInsideAndAlone(size: CGSize, row: Layout.Row) {
        let layout = Layout(size: size, row: row, hasGlobe: false)
        let frames = [layout.left, layout.second, layout.main, layout.progress].compactMap(\.self)
        #expect(frames.count == [.working: 3, .three: 3, .two: 2, .question: 2, .empty: 0][row])
        // Below a button stands its name.
        let room = CGRect(x: 16, y: 0, width: size.width - 32, height: size.height - 19)
        for (index, frame) in frames.enumerated() {
            #expect(room.contains(frame), "\(frame) in \(size)")
            #expect(frame.width >= 50 && frame.height >= 50)
            for other in frames.dropFirst(index + 1) {
                #expect(!frame.insetBy(dx: -11, dy: 0).intersects(other), "\(frame) and \(other)")
            }
        }
    }

    // Bug: a second tap where Throw away was throws the recording away.
    @Test(arguments: sizes)
    func keepTakesThePlaceOfThrowAway(size: CGSize) throws {
        let question = Layout(size: size, row: .question, hasGlobe: false)
        let keep = try #require(question.left)
        let throwAway = try #require(question.main)
        for row in [Layout.Row.working, .three, .two] {
            let before = Layout(size: size, row: row, hasGlobe: false)
            #expect(keep.contains(try #require(before.left)))
            #expect(!throwAway.intersects(try #require(before.left)))
            if let later = before.second { #expect(keep.contains(later)) }
        }
    }

    // Bug: the buttons jump when the listening sheet becomes this one, whose X and check mark stand 44 points above the
    // lower edge.
    @Test(arguments: sizes, Layout.Row.allCases)
    func theRowStandsWhereTheOtherOneStood(size: CGSize, row: Layout.Row) {
        let layout = Layout(size: size, row: row, hasGlobe: false)
        for frame in [layout.left, layout.second, layout.main, layout.progress].compactMap(\.self) {
            #expect(frame.midY == size.height - 44)
        }
        #expect(layout.left == nil || layout.left?.minX == 16)
        #expect(layout.main == nil || layout.main?.maxX == size.width - 16)
    }

    // Bug: with large text the words run into the buttons, or half a line looks out.
    @Test(arguments: sizes, heights)
    func theTextEndsAboveTheButtons(size: CGSize, heights: Layout.Heights) {
        for hasGlobe in [true, false] {
            let layout = Layout(size: size, row: .three, hasGlobe: hasGlobe)
            let text = layout.text(heights)
            #expect(text.words.maxY <= size.height - 44 - 25 - 8 || text.lineCount == 0)
            #expect(text.fact.maxY <= size.height - 44 - 25)
            #expect(text.fact.minY >= text.title.maxY)
            #expect(text.introduction.map { $0.minY >= text.fact.maxY && $0.maxY <= text.words.minY } ?? true)
            #expect(text.introduction == nil || text.lineCount > 0, "an introduction to nothing")
            #expect(text.words.height == CGFloat(text.lineCount) * heights.word)
            #expect(text.words.minX == (hasGlobe ? 50 : 20) && text.words.maxX == size.width - 20)
        }
    }

    // Bug: the picture shows three lines of words, and there is only one.
    @Test func theWordsGetTheLinesOfThePicture() {
        let upright = Layout(size: CGSize(width: 390, height: 264), row: .three, hasGlobe: false)
        #expect(upright.text(Self.heights[0]).lineCount == 3)
        #expect(upright.text(Self.heights[1]).lineCount == 2)
        #expect(upright.text(Self.heights[2]).lineCount >= 2)
        #expect(upright.text(Self.heights[3]).lineCount >= 1)
        let onItsSide = Layout(size: CGSize(width: 692, height: 206), row: .three, hasGlobe: false)
        #expect(onItsSide.text(Self.heights[0]).lineCount == 2)
        #expect(onItsSide.text(Self.heights[2]).lineCount >= 1)
    }
}

@Suite struct ExcerptTests {
    /// A line of so many characters.
    private func fits(_ limit: Int) -> (String) -> Bool { { $0.count <= limit } }
    private let text = "Hi all, thanks for the list. I looked at the plan."

    // Bug: a cut in the middle of a word, or without the dots that say so.
    @Test(arguments: [
        (
            100, "Hi all, thanks for the list. I looked at the plan.",
            "Hi all, thanks for the list. I looked at the plan."
        ),
        (30, "Hi all, thanks for the list …", "… list. I looked at the plan."),
        (12, "Hi all …", "… the plan."),
        (4, "Hi …", ""),
        (3, "", ""),
    ])
    func itIsCutBetweenTwoWords(limit: Int, beginning: String, end: String) {
        #expect(Excerpt.of(text, .beginning, fits: fits(limit)) == beginning)
        #expect(Excerpt.of(text, .end, fits: fits(limit)) == end)
    }

    // Bug: a dictated list takes all lines with its breaks, or a text without spaces is one word that never fits.
    @Test func everyTextHasOne() {
        #expect(Excerpt.of("One\n\n  two\tthree ", .end, fits: fits(20)) == "One two three")
        #expect(Excerpt.of("", .end, fits: fits(20)) == "")
        let unspaced = String(repeating: "あいうえお", count: 20)
        #expect(Excerpt.of(unspaced, .end, fits: fits(12)) == "… " + unspaced.suffix(10))
        #expect(Excerpt.of(unspaced, .beginning, fits: fits(12)) == unspaced.prefix(10) + " …")
    }
}
