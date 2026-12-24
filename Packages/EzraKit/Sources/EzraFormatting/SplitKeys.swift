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
        var rows = characters.map { (left: keys($0), right: keys($1)) }
        rows[2].left.insert(outer, at: 0)
        rows[2].right.append(.delete)
        let globe: [Key] = layout.keys.contains(.globe) ? [.globe] : []
        rows.append((left: globe + [next, .layer(.emoji), .space], right: [.space, .enter]))
        return rows
    }

    private static func keys(_ characters: String) -> [Key] { characters.map { .character(String($0)) } }

    func slots(spacing: CGFloat, lineSpacing: CGFloat) -> [KeyLayout.Slot] {
        rows.enumerated().flatMap { index, row in
            let left = cells(for: row.left, inRow: index)
            let right = cells(for: row.right.reversed(), inRow: index).reversed().map { cell in
                (key: cell.key, drawn: mirrored(cell.drawn), touched: mirrored(cell.touched))
            }
            let cells = left.map { ($0, false) } + right.map { ($0, row.left.contains($0.key)) }
            return cells.map { cell, isSecond in
                KeyLayout.Slot(
                    place: .init(cell.key, isSecond: isSecond),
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
        let others = keys.count - small
        // The space bar takes the place of four letters, or of three beside three small keys. So it starts on a line
        // that goes on from the rows above.
        let units = keys.contains(.space) ? (small > 2 ? 3 : 4) : CGFloat(others)
        let from = end - units * unit
        let edges =
            (0..<small).map { margin + (from - margin) * CGFloat($0) / CGFloat(small) }
            + (0...others).map { from + units * unit * CGFloat($0) / CGFloat(others) }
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
}
