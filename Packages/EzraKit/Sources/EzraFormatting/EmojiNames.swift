import Foundation

/// Says which emoji a word or a name stands for, such as "check" or "thumbs up". From the file that
/// `scripts/update-emoji-list.py` makes for each language.
///
/// Only whole words and whole names count, so nothing flickers while a longer word is typed.
public struct EmojiNames: Sendable {
    /// In front of a name that counts only with a capital, such as that of a country. The script has the same.
    private static let capital = "^"

    private let lines: SortedLines

    public init(_ data: Data) { lines = SortedLines(data) }

    /// The name of the file, without its extension.
    public static func fileName(for language: String) -> String { "emoji-names-\(language)" }

    /// One or two emoji for what stands in front of the cursor, the better one first. What the user has added for it
    /// comes first, then what he took for it before, and then what he types often. Empty for most words.
    ///
    /// - Parameters:
    ///   - memory: read only if there is an emoji.
    ///   - learned: what was learned, or nil.
    ///   - canDraw: whether iOS has a picture for this text. It is asked only about what an older iOS may not have.
    public func suggestions(
        for context: WordContext, memory: () -> EmojiMemory, learned: Memory? = nil,
        canDraw: (String) -> Bool
    ) -> [SuggestedEmoji] {
        for name in context.ending?.names ?? [] {
            let added = learned?.addedEmoji(for: name) ?? []
            let value = value(for: name)
            guard value != nil || !added.isEmpty else { continue }
            var emoji = (value ?? "").utf8.split(separator: UInt8(ascii: " ")).compactMap {
                Emoji(token: $0, canDraw: canDraw)
            }
            .filter { learned?.hides("\($0.text) \(name)") != true }
            for text in added where !emoji.contains(where: { $0.text == text }) && canDraw(text) {
                emoji.append(Emoji(text: text, takesTone: false))
            }
            guard !emoji.isEmpty else { return [] }
            let memory = memory()
            let used = memory.used
            func rank(_ index: Int) -> (Int, Int, Int, Int) {
                let text = emoji[index].text
                return (
                    added.firstIndex(of: text) ?? .max, -(learned?.uses(of: text, for: name) ?? 0),
                    used.firstIndex(of: text) ?? .max, index
                )
            }
            return emoji.indices.sorted { rank($0) < rank($1) }.prefix(2).map {
                SuggestedEmoji(
                    emoji: emoji[$0], text: memory.text(of: emoji[$0]), name: name,
                    isDictated: context.isDictated)
            }
        }
        return []
    }

    private func value(for name: String) -> String? {
        let key = Self.key(name)
        // "Turkey" is the country, and "turkey" the bird.
        let country = name.first?.isUppercase == true ? lines.value(for: Self.capital + key) : nil
        return country ?? lines.value(for: key)
    }

    /// `name_key` in the script does the same to what is in the file. An apostrophe stays, because "we'll" is not "well".
    static func key(_ name: String) -> String {
        let plain = WordContext.key(name).decomposedStringWithCanonicalMapping.unicodeScalars
            .filter { !$0.isLatinAccent }
        return String(String.UnicodeScalarView(plain)).precomposedStringWithCanonicalMapping
            .replacing(" ", with: "_")
    }
}

/// The last words in front of the cursor, for an emoji that can stand for them.
struct WordEnding: Equatable, Sendable {
    private static let mostWords = 3
    /// Room for three long words and the marks behind them.
    private static let reach = 100
    /// They may stand between a word and its emoji, as in "congrats!".
    private static let marks: Set<Character> = [".", "!", "?", "…"]
    /// Behind these, a word begins as it does behind a space. Behind others it is a part of something, as in "@fire".
    private static let openings: Set<Character> = ["(", "[", "{", "\"", "'", "“", "‘"]

    /// The last three words together, the last two, and the last one, as they were typed. Never empty.
    let names: [String]
    /// The cursor is right behind the last letter, so the word can still change.
    let isOpen: Bool

    /// Nil if no word stands there: at most one space may follow it, and the marks that end a sentence.
    init?(_ text: String) {
        var rest = text.suffix(Self.reach)
        let isCut = rest.startIndex > text.startIndex
        if rest.last == " " { rest.removeLast() }
        while let last = rest.last, Self.marks.contains(last) { rest.removeLast() }
        isOpen = rest.endIndex == text.endIndex
        var names: [String] = []
        while names.count < Self.mostWords {
            let (front, word) = WordContext.split(String(rest))
            let isWhole = front.last.map { $0.isWhitespace || Self.openings.contains($0) } ?? !isCut
            guard !word.isEmpty, isWhole else { break }
            names.insert(names.first.map { "\(word) \($0)" } ?? String(word), at: 0)
            guard front.last == " " else { break }
            rest = front.dropLast()
        }
        guard !names.isEmpty else { return nil }
        self.names = names
    }
}

/// An emoji at the right of the suggested words, for the word or the name in front of the cursor.
public struct SuggestedEmoji: Equatable, Sendable {
    public let emoji: Emoji
    /// What a tap types: the emoji in the skin tone that the user has chosen for it.
    public let text: String
    /// What it stands for, as it was typed.
    let name: String
    /// A dictation is never changed, so the emoji then comes after it.
    let isDictated: Bool

    /// The narrowest place that a finger hits.
    private static let narrowest: CGFloat = 44

    /// How many fit beside each other into the last place of the bar. Never more than two, and never none.
    public static func count(in width: CGFloat) -> Int { width >= 2 * narrowest ? 2 : 1 }

    /// What a tap does. The emoji takes the place of the word while the cursor is right behind it, and comes after a
    /// finished one. Nil if something else stands there by now, even with one letter more or less.
    public func edit(at cursor: CursorContext) -> SuggestedWord.Edit? {
        guard !cursor.hasSelection, let ending = WordEnding(cursor.before), ending.names.contains(name),
            !ending.isOpen || !WordContext.isInsideWord(cursor.after)
        else { return nil }
        let deletions = ending.isOpen && !isDictated ? name.count : 0
        let before = String(cursor.before.dropLast(deletions))
        return .init(
            deletions: deletions, insertion: InsertionSpacing.fit(text, before: before, after: nil),
            before: cursor.after)
    }
}
