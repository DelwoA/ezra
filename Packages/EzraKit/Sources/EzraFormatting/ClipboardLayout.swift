import CoreGraphics

/// How the copies are laid out. In points.
public enum ClipboardLayout {
    public static let margin: CGFloat = 8
    public static let gap: CGFloat = 6
    /// About fifteen characters in each line of a card.
    static let cardWidth: CGFloat = 130

    /// Three beside each other on every iPhone, and more on its side. With very large text there are rows, because a
    /// line of a card would hold a single word.
    ///
    /// - Parameter isList: whether the user wants rows anyway.
    public static func columns(in width: CGFloat, isList: Bool, hasLargeText: Bool) -> Int {
        isList || hasLargeText ? 1 : max(3, Int((width - 2 * margin + gap) / (cardWidth + gap)))
    }

    /// Whole points, so that the edges are sharp.
    public static func cardWidth(in width: CGFloat, columns: Int) -> CGFloat {
        let gaps = 2 * margin + CGFloat(columns - 1) * gap
        return max(1, ((width - gaps) / CGFloat(columns)).rounded(.down))
    }
}
