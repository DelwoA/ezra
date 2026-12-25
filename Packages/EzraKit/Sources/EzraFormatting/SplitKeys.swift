import CoreGraphics

/// The keys in two halves, for a phone on its side. Each row starts a step further in than the row above it, and the
/// right half is the mirror of the left one. So the gap between them is a staircase in the form of a V.
struct SplitKeys {
    /// How much further in a row starts for each point that it is lower down.
    private static let slope: CGFloat = 0.5
    /// The gap in the last row, as a part of the width.
    private static let tip: CGFloat = 0.055
    /// Letters in each half.
    private static let columns: CGFloat = 5
    /// A letter that reacts on less is narrower than one on most upright iPhones. No iPhone on its side is known to be
    /// that narrow, but the view is for a moment, while the phone turns.
    static let narrowestLetter: CGFloat = 36

    private let rows: [(left: [Key], right: [Key])]
    private let width: CGFloat
    private let rowHeight: CGFloat
    private let margin: CGFloat
    /// What a letter takes, with the space around it.
    private let unit: CGFloat

    /// Nil if this layout stays in one piece, or if there is too little room for two.
    init?(_ layout: KeyLayout, in size: CGSize, margin: CGFloat) {
        guard let rows = Self.rows(of: layout) else { return nil }
        self.rows = rows
        self.margin = margin
        width = Self.exact(size.width)
        rowHeight = Self.exact(size.height / CGFloat(rows.count))
        let lastStart = CGFloat(rows.count - 1) * Self.slope * rowHeight
        unit = (width * (1 - Self.tip) - 2 * (margin + lastStart)) / (2 * Self.columns)
        guard unit >= Self.narrowestLetter else { return nil }
    }

    /// A number that adds up without a rounding error. So the edges of two neighbours are the same number, and no point
    /// lies between them.
    private static func exact(_ value: CGFloat) -> CGFloat { (value * 256).rounded() / 256 }

    /// G and V are on both sides, because either thumb may type them. The numbers and symbols have the same frames as
    /// the letters. A few more symbols fill the places of the second G and V.
    private static func rows(of layout: KeyLayout) -> [(left: [Key], right: [Key])]? {
        let characters: [(String, String)]
        let outer: Key
        let next: Key
        switch layout.layer {
        case .letters:
            characters = [("qwert", "yuiop"), ("asdfg", "ghjkl"), ("zxcv", "vbnm")]
            (outer, next) = (.shift, .layer(.numbers))
        case .numbers:
            characters = [("12345", "67890"), ("-/:;(", ")$&@\""), (".,?!", "'%+=")]
            (outer, next) = (.layer(.symbols), .layer(.letters))
        case .symbols:
            characters = [("[]{}#", "%^*+="), ("_\\|~<", ">€£¥•"), (".,?!", "'°…§")]
            (outer, next) = (.layer(.numbers), .layer(.letters))
        // A row below something else.
        default: return nil
        }
        func keys(_ characters: String) -> [Key] { characters.map(layout.money.key) }
        var rows = characters.map { (left: keys($0), right: keys($1)) }
        rows[2].left.insert(outer, at: 0)
        rows[2].right.append(.delete)
        let globe: [Key] = layout.keys.contains(.globe) ? [.globe] : []
        let emoji: [Key] = layout.field.hasEmoji ? [.layer(.emoji)] : []
        rows.append(
            (left: globe + [next] + emoji + [.space], right: besideReturn(in: layout) + [.enter]))
        return rows
    }

    /// Between the gap and Return, where a thumb reaches them. The left half never changes. An address needs no second
    /// space bar.
    private static func besideReturn(in layout: KeyLayout) -> [Key] {
        switch (layout.field, layout.layer) {
        case (.address, .letters): [.character("."), .character("/"), .character(WebEndings.com)]
        case (.mail, .letters): [.space, .character("@"), .character(".")]
        case (.social, .letters): [.space, .character("@"), .character("#")]
        case (.webSearch, _): [.space, .character(".")]
        default: [.space]
        }
    }

    func slots(spacing: CGFloat, lineSpacing: CGFloat) -> [KeyLayout.Slot] {
        var seen: Set<Key> = []
        return rows.enumerated().flatMap { index, row in
            let left = cells(for: row.left, inRow: index)
            let right = cells(for: row.right.reversed(), inRow: index).reversed().map { cell in
                (key: cell.key, drawn: mirrored(cell.drawn), touched: mirrored(cell.touched))
            }
            return (left + right).map { cell in
                KeyLayout.Slot(
                    place: .init(cell.key, isSecond: !seen.insert(cell.key).inserted),
                    frame: cell.drawn.insetBy(dx: spacing / 2, dy: lineSpacing / 2), touchFrame: cell.touched)
            }
        }
    }

    private func mirrored(_ rect: CGRect) -> CGRect {
        CGRect(x: width - rect.maxX, y: rect.minY, width: rect.width, height: rect.height)
    }

    /// The keys of one half, from the outer edge to the gap, with the place of the left half.
    private func cells(for keys: [Key], inRow row: Int) -> [(key: Key, drawn: CGRect, touched: CGRect)] {
        let y = CGFloat(row) * rowHeight
        let end = margin + Self.columns * unit + Self.slope * y
        // First the keys at the outer edge that are neither a character nor a space bar.
        let small = keys.prefix { !$0.typesText }.count
        let others = keys.dropFirst(small)
        // The last row takes the place of four letters, or of three beside three small keys. So it starts on a line that
        // goes on from the rows above.
        let units = row == rows.count - 1 ? (small > 2 ? 3 : 4) : CGFloat(others.count)
        let from = end - units * unit
        // There, each character is as wide as a letter, and the space bar or ".com" has the rest.
        let characters = CGFloat(others.count { !$0.isWide })
        var edges = (0..<small).map { margin + (from - margin) * CGFloat($0) / CGFloat(small) } + [from]
        var x = from
        for key in others {
            x += (key.isWide ? units - characters : 1) * unit
            edges.append(x)
        }
        let lines = edges.map(Self.exact)
        return keys.enumerated().map { index, key in
            let (x, next) = (lines[index], lines[index + 1])
            // The outermost key also takes the margin and the indent beside it, and the innermost one its half of the
            // gap.
            let left = index == 0 ? 0 : x
            let right = index == keys.count - 1 ? width / 2 : next
            return (
                key, CGRect(x: x, y: y, width: next - x, height: rowHeight),
                CGRect(x: left, y: y, width: right - left, height: rowHeight)
            )
        }
    }
}

extension Key {
    fileprivate var typesText: Bool {
        switch self {
        case .character, .space: true
        case .shift, .delete, .enter, .layer, .globe: false
        }
    }

    /// The one key of the last row that gets what the others leave.
    fileprivate var isWide: Bool { self == .space || self == .character(WebEndings.com) }
}
