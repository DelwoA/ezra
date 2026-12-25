import CoreGraphics

/// Where each emoji is in a list that scrolls sideways. In points. The groups stand side by side, and each is filled
/// column by column.
public struct EmojiGrid: Equatable, Sendable {
    /// A place in the list, which stays the same when the phone turns and a column gets shorter.
    public struct Place: Equatable, Sendable {
        public let group: Int
        public let item: Int

        public init(group: Int, item: Int = 0) {
            self.group = group
            self.item = item
        }
    }

    /// From one emoji to the next, as on Apple's keyboard on every iPhone. The last column is cut where it is.
    private static let columnWidth: CGFloat = 53.67
    /// The first emoji is then 13 points from the edge, because its picture is narrower than its column.
    private static let groupMargin: CGFloat = 6.5
    /// The same two for a single row.
    private static let rowSpacing: CGFloat = 56
    private static let rowMargin: CGFloat = 11.7
    /// A group is in front a little before its first column has reached the edge.
    private static let lead: CGFloat = 30

    /// How many emoji each group has.
    public let counts: [Int]
    private let rows: Int
    private let cell: CGSize
    /// On both sides of each group.
    private let margin: CGFloat
    /// Above the first row.
    private let top: CGFloat

    /// Nothing.
    public init() {
        self.init(counts: [], rows: 1, cellWidth: Self.columnWidth, margin: 0, height: 0)
    }

    private init(counts: [Int], rows: Int, cellWidth: CGFloat, margin: CGFloat, height: CGFloat) {
        self.counts = counts
        self.rows = rows
        self.margin = margin
        let cellHeight = max(1, (height / CGFloat(rows)).rounded(.down))
        cell = CGSize(width: cellWidth, height: cellHeight)
        top = max(0, (height - CGFloat(rows) * cellHeight) / 2)
    }

    /// All groups of the panel.
    public static func groups(_ counts: [Int], rows: Int, height: CGFloat) -> EmojiGrid {
        EmojiGrid(counts: counts, rows: rows, cellWidth: columnWidth, margin: groupMargin, height: height)
    }

    /// One row that goes on beyond the edge. The last emoji on the screen is cut in half, so that everybody sees that
    /// there are more.
    public static func row(of count: Int, in size: CGSize) -> EmojiGrid {
        let width = max(0, size.width - rowMargin)
        let whole = max(0, (width / rowSpacing - 0.5).rounded())
        return EmojiGrid(
            counts: [count], rows: 1, cellWidth: max(1, width / (whole + 0.5)), margin: rowMargin,
            height: size.height)
    }

    private func columns(_ group: Int) -> Int { (counts[group] + rows - 1) / rows }

    private func width(_ group: Int) -> CGFloat { CGFloat(columns(group)) * cell.width + 2 * margin }

    private func start(_ group: Int) -> CGFloat { (0..<group).reduce(0) { $0 + width($1) } }

    /// Of everything together.
    public var size: CGSize {
        CGSize(width: start(counts.count), height: 2 * top + CGFloat(rows) * cell.height)
    }

    public func frame(of place: Place) -> CGRect {
        CGRect(
            x: start(place.group) + margin + CGFloat(place.item / rows) * cell.width,
            y: top + CGFloat(place.item % rows) * cell.height, width: cell.width, height: cell.height)
    }

    /// The empty strip in front of a group.
    public func strip(before group: Int) -> CGRect {
        CGRect(x: start(group), y: 0, width: margin, height: size.height)
    }

    /// The groups in this part of the list, and which of their emoji are in it.
    public func visible(from left: CGFloat, to right: CGFloat) -> [(group: Int, items: Range<Int>)] {
        // iOS may ask for more than there is, and an endless width is no number of columns.
        let (left, right) = (max(0, left), min(size.width, right))
        return counts.indices.compactMap { group in
            let start = start(group)
            guard start < right, start + width(group) > left else { return nil }
            func column(at x: CGFloat) -> CGFloat { (x - start - margin) / cell.width }
            let first = max(0, Int(column(at: left).rounded(.down)))
            let end = max(first, Int(column(at: right).rounded(.up)))
            return (group, min(first * rows, counts[group])..<min(end * rows, counts[group]))
        }
    }

    // MARK: Scrolling

    /// Which group the user looks at.
    ///
    /// - Parameter offset: how far the list is scrolled.
    public func group(at offset: CGFloat) -> Int {
        counts.indices.last { start($0) <= offset + Self.lead } ?? 0
    }

    /// The first column that is on the screen, or nearly.
    public func place(at offset: CGFloat) -> Place {
        let group = group(at: offset)
        guard counts.indices.contains(group) else { return Place(group: 0) }
        let column = Int(((offset - start(group)) / cell.width).rounded())
        return Place(group: group, item: min(max(0, column), max(0, columns(group) - 1)) * rows)
    }

    /// How far to scroll so that this place is at the left edge. Never beyond the end.
    ///
    /// - Parameter width: of what can be seen of the list.
    public func offset(of place: Place, width: CGFloat) -> CGFloat {
        guard counts.indices.contains(place.group) else { return 0 }
        let end = max(0, size.width - width)
        return min(start(place.group) + CGFloat(place.item / rows) * cell.width, end)
    }
}

/// Where the parts of the emoji panel are. In points.
public enum EmojiLayout {
    /// What a finger hits. Drawn, the field is a little lower and narrower.
    static let fingerHeight: CGFloat = 44
    public static let searchField: CGFloat = 46
    private static let emojiRow: CGFloat = 54
    /// The round ground behind the symbol of the group on screen.
    public static let mark: CGFloat = 30
    /// How far the signs of the last row are below its middle, as on Apple's keyboard. The mark then ends where the
    /// keyboard does.
    public static let signDrop: CGFloat = 6.5
    /// Between the last symbol and delete. A finger there means the last one.
    public static let symbolRoom: CGFloat = 6.5

    /// Of the keyboard while all emoji are there. It is higher than with the keys, also with the phone on its side, and
    /// all rows of emoji have their full size, as on Apple's keyboard.
    public static func height(isUpright: Bool) -> CGFloat {
        searchField + CGFloat(rows(isUpright: isUpright)) * emojiRow + fingerHeight
    }

    /// How many emoji are in a column.
    public static func rows(isUpright: Bool) -> Int { isUpright ? 4 : 3 }

    /// All emoji, with the field above them and the symbols of the groups below.
    public static func panel(in size: CGSize) -> (field: CGRect, list: CGRect, bottom: CGRect) {
        let bottom = fingerHeight
        // While the phone turns, the keyboard is too low for a moment.
        let list = max(0, size.height - searchField - bottom)
        return (
            CGRect(x: 0, y: 0, width: size.width, height: searchField),
            CGRect(x: 0, y: searchField, width: size.width, height: list),
            CGRect(x: 0, y: searchField + list, width: size.width, height: bottom)
        )
    }

    /// During a search: the field, which stays where it is, and the row of what was found, above the keys.
    ///
    /// - Parameter size: of both together.
    public static func search(in size: CGSize) -> (field: CGRect, row: CGRect) {
        (
            CGRect(x: 0, y: 0, width: size.width, height: searchField),
            CGRect(x: 0, y: searchField, width: size.width, height: max(0, size.height - searchField))
        )
    }
}
