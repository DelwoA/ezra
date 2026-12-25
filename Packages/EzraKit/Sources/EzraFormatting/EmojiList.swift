import CoreGraphics

/// One emoji of the keyboard.
public struct Emoji: Hashable, Sendable {
    /// Without a skin tone, so people and hands are yellow.
    public let text: String
    /// Whether it also comes in the five skin tones.
    public let takesTone: Bool

    private static let tones = (0x1F3FB...0x1F3FF).compactMap(Unicode.Scalar.init)
    /// Asks for a picture where a character is also a letter or a sign. A tone does so too, and takes its place.
    private static let pictureMark: Unicode.Scalar = "\u{FE0F}"
    private static let people: Set<Unicode.Scalar> = ["👨", "👩", "🧑"]

    /// The yellow one, and then from light to dark. Only the emoji itself if it takes no tone.
    public var variants: [String] { takesTone ? [text] + Self.tones.map(text(in:)) : [text] }

    /// Unicode puts the tone behind the first character, and of two people, behind the second one too. That is also
    /// where scripts/update-emoji-list.py expects it. Two people never get two different tones here.
    private func text(in tone: Unicode.Scalar) -> String {
        let last = text.unicodeScalars.count - 1
        var toned = String.UnicodeScalarView()
        for (index, scalar) in text.unicodeScalars.enumerated() {
            if index == 1, scalar == Self.pictureMark { continue }
            toned.append(scalar)
            if index == 0 || (index == last && Self.people.contains(scalar)) { toned.append(tone) }
        }
        return String(toned)
    }
}

/// The groups, in the order of the keyboard.
public enum EmojiGroup: String, CaseIterable, Sendable {
    case smileys
    case people
    case nature
    case food
    case activity
    case travel
    case objects
    case symbols
    case flags

    /// - Parameter canDraw: whether iOS has a picture for this text. It is asked only about what an older iOS may not
    ///   have.
    func emoji(canDraw: (String) -> Bool) -> [Emoji] {
        data.utf8.split { $0 == UInt8(ascii: " ") || $0 == UInt8(ascii: "\n") }.compactMap { token in
            var token = token
            let isNew = token.last == UInt8(ascii: "?")
            if isNew { token.removeLast() }
            let takesTone = token.last == UInt8(ascii: "+")
            if takesTone { token.removeLast() }
            let emoji = Emoji(text: String(Substring(token)), takesTone: takesTone)
            guard isNew else { return emoji }
            guard canDraw(emoji.text) else { return nil }
            // Some got their tones years after the emoji itself.
            return Emoji(text: emoji.text, takesTone: takesTone && emoji.variants.allSatisfy(canDraw))
        }
    }
}

/// All emoji that this iOS can draw.
public struct EmojiList: Sendable {
    public let groups: [(group: EmojiGroup, emoji: [Emoji])]

    public init(canDraw: (String) -> Bool) {
        groups = EmojiGroup.allCases.map { ($0, $0.emoji(canDraw: canDraw)) }
    }

    /// Those of the list with these texts, in the order of the texts.
    func emoji(for texts: [String]) -> [Emoji] {
        let wanted = Set(texts)
        var found: [String: Emoji] = [:]
        for group in groups {
            for emoji in group.emoji where wanted.contains(emoji.text) { found[emoji.text] = emoji }
        }
        return texts.compactMap { found[$0] }
    }
}

/// How the emoji are laid out. In points.
public enum EmojiLayout {
    static let fingerWidth: CGFloat = 44
    /// Left and right of the emoji.
    public static let sideMargin: CGFloat = 7
    /// A group is in front a little before its name has reached the top.
    static let lead: CGFloat = 30

    /// As many as fit, each at least as wide as a finger needs.
    public static func columns(in width: CGFloat) -> Int { max(1, Int(width / fingerWidth)) }

    /// How wide an emoji is in a row that goes on beyond the edge: the last one on the screen is cut in half, so that
    /// everybody sees that there are more.
    public static func widthWithMore(in width: CGFloat) -> CGFloat {
        max(1, (width / (CGFloat(columns(in: width)) - 0.5)).rounded(.down))
    }

    /// The search field and the row of emoji at the top.
    ///
    /// - Parameters:
    ///   - size: the width of the keyboard, and the height of the field and the row together.
    ///   - fieldHeight: how much of that the field has for itself, above the row. Zero with the phone on its side: there is
    ///     no height to spare, and the field stands to the left of the row.
    public static func head(in size: CGSize, fieldHeight: CGFloat, rowHeight: CGFloat) -> (
        field: CGRect, row: CGRect
    ) {
        let width = max(0, size.width - 2 * sideMargin)
        // The row ends one point above the line that is below it.
        let row = CGRect(
            x: sideMargin, y: fieldHeight + 3, width: width,
            height: max(0, min(rowHeight, size.height - fieldHeight - 7)))
        guard fieldHeight == 0 else {
            return (CGRect(x: sideMargin, y: 0, width: width, height: fieldHeight), row)
        }
        let field = CGRect(x: sideMargin, y: 0, width: (width * 0.38).rounded(), height: size.height)
        let left = field.maxX + sideMargin
        return (field, CGRect(x: left, y: row.minY, width: max(0, row.maxX - left), height: row.height))
    }

    /// Which group the user looks at.
    ///
    /// - Parameters:
    ///   - offset: how far the list is scrolled.
    ///   - starts: where each group begins, from the top.
    ///   - isAtEnd: whether the list cannot scroll any further. The last group may be too short to reach the top.
    public static func group(at offset: CGFloat, starts: [CGFloat], isAtEnd: Bool) -> Int {
        if isAtEnd { return max(0, starts.count - 1) }
        return starts.lastIndex { $0 <= offset + lead } ?? 0
    }
}
