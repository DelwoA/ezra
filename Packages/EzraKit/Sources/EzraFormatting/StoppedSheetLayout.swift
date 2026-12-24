import CoreGraphics
import Foundation

/// Where everything stands on the sheet of a stopped dictation, from the narrowest iPhone to one on its side.
///
/// The buttons stand in one row, whose middle is that of the row on the listening sheet. So the X becomes the bin and the
/// check mark becomes the main button without a jump.
public struct StoppedSheetLayout: Equatable, Sendable {
    /// What stands in the row at the bottom.
    public enum Row: CaseIterable, Sendable {
        /// Two small buttons, and beside them that the app works.
        case working
        /// Two small buttons and the main one.
        case three
        /// A small button and the main one.
        case two
        /// A wide button where the small ones were, and one that is as wide as "Throw away".
        case question
        case empty
    }

    /// Of the texts, in the size that the user has chosen.
    public struct Heights: Equatable, Sendable {
        public var title: CGFloat
        /// All lines of it.
        public var fact: CGFloat
        /// One line of it.
        public var factLine: CGFloat
        /// Nil if nothing introduces the words.
        public var introduction: CGFloat?
        /// One line of the words.
        public var word: CGFloat

        public init(
            title: CGFloat, fact: CGFloat, factLine: CGFloat, introduction: CGFloat?, word: CGFloat
        ) {
            self.title = title
            self.fact = fact
            self.factLine = factLine
            self.introduction = introduction
            self.word = word
        }
    }

    public struct Text: Equatable, Sendable {
        public var title: CGRect
        public var fact: CGRect
        /// Nil also where no word has room.
        public var introduction: CGRect?
        public var words: CGRect
        public var lineCount: Int
    }

    private static let side: CGFloat = 16
    private static let button: CGFloat = 50
    private static let gap: CGFloat = 12
    /// "Throw away", once the sheet has asked.
    private static let throwAway: CGFloat = 120
    /// On a phone on its side a button of the full width would be a bar.
    private static let widest: CGFloat = 340

    private let size: CGSize
    private let textStart: CGFloat
    /// The middle of all buttons, and of the line that stands in their place.
    public let middle: CGFloat
    public let left: CGRect?
    public let second: CGRect?
    public let main: CGRect?
    /// Where the app says that it writes, in the place that the main button gets afterwards.
    public let progress: CGRect?

    /// - Parameter hasGlobe: the key that changes the keyboard stands in the upper left corner.
    public init(size: CGSize, row: Row, hasGlobe: Bool) {
        self.size = size
        textStart = hasGlobe ? 50 : 20
        let middle = size.height - 44
        self.middle = middle

        func frame(_ x: CGFloat, _ width: CGFloat) -> CGRect {
            CGRect(x: x, y: middle - Self.button / 2, width: width, height: Self.button)
        }
        /// From the right edge, up to what stands on the left.
        func fromRight(after neighbour: CGRect) -> CGRect {
            let width = min(Self.widest, size.width - Self.side - neighbour.maxX - Self.gap)
            return frame(size.width - Self.side - width, width)
        }
        let first = frame(Self.side, Self.button)
        let next = frame(first.maxX + Self.gap, Self.button)
        switch row {
        case .working: (left, second, main, progress) = (first, next, nil, fromRight(after: next))
        case .three: (left, second, main, progress) = (first, next, fromRight(after: next), nil)
        case .two: (left, second, main, progress) = (first, nil, fromRight(after: first), nil)
        case .question:
            let last = frame(size.width - Self.side - Self.throwAway, Self.throwAway)
            let keep = frame(Self.side, min(Self.widest, last.minX - Self.gap - Self.side))
            (left, second, main, progress) = (keep, nil, last, nil)
        case .empty: (left, second, main, progress) = (nil, nil, nil, nil)
        }
    }

    public var textWidth: CGFloat { size.width - textStart - 20 }

    /// The words get as many whole lines as there is room for, at most three, and two below more than one line.
    public func text(_ heights: Heights) -> Text {
        func frame(_ y: CGFloat, _ height: CGFloat) -> CGRect {
            CGRect(x: textStart, y: y, width: textWidth, height: height)
        }
        let title = frame(size.height < 230 ? 10 : 16, heights.title)
        let fact = frame(title.maxY + 2, heights.fact)
        let introduction = heights.introduction.map { frame(fact.maxY + 10, $0) }
        let top = introduction.map { $0.maxY + 1 } ?? fact.maxY + 13
        let isLong = introduction != nil || heights.fact > heights.factLine * 1.5
        let space = middle - Self.button / 2 - 8 - top
        let lineCount = heights.word > 0 ? min(isLong ? 2 : 3, max(0, Int(space / heights.word))) : 0
        return Text(
            title: title, fact: fact, introduction: lineCount > 0 ? introduction : nil,
            words: frame(top, CGFloat(lineCount) * heights.word), lineCount: lineCount)
    }
}
