import CoreGraphics

/// One emoji of the keyboard.
public struct Emoji: Hashable, Sendable {
    /// Without a skin tone, so people and hands are yellow.
    public let text: String
    /// Whether it also comes in the five skin tones.
    public let takesTone: Bool

    init(text: String, takesTone: Bool) { (self.text, self.takesTone) = (text, takesTone) }

    /// As the script writes it: `+` stands behind an emoji that takes a skin tone, and `?` behind one that an older iOS
    /// may not draw. Nil if this iOS has no picture for it.
    ///
    /// - Parameter canDraw: whether iOS has a picture for this text. It is asked only about those with a `?`.
    init?(token: Substring.UTF8View, canDraw: (String) -> Bool) {
        var token = token
        let isNew = token.last == UInt8(ascii: "?")
        if isNew { token.removeLast() }
        let takesTone = token.last == UInt8(ascii: "+")
        if takesTone { token.removeLast() }
        self.init(text: String(Substring(token)), takesTone: takesTone)
        guard isNew else { return }
        guard canDraw(text) else { return nil }
        // Some got their tones years after the emoji itself.
        self.init(text: text, takesTone: takesTone && variants.allSatisfy(canDraw))
    }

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
    /// And people.
    case smileys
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
        data.utf8.split { $0 == UInt8(ascii: " ") || $0 == UInt8(ascii: "\n") }.compactMap {
            Emoji(token: $0, canDraw: canDraw)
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

/// What the panel shows, from left to right.
public enum EmojiPage: Hashable, Sendable {
    /// The ones that are used most.
    case frequent
    case group(EmojiGroup)

    public static let all = [.frequent] + EmojiGroup.allCases.map(EmojiPage.group)
}
