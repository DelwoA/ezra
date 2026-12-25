/// Adds the spaces a dictation needs to fit between the text on either side of the cursor.
public enum InsertionSpacing {
    /// Pass what the text document proxy reports. It reports nil when it knows nothing, and then no space
    /// is added on that side.
    public static func fit(_ text: String, before: String?, after: String?) -> String {
        guard let first = text.first, let last = text.last else { return text }
        let leading = needsSpace(after: before ?? "", beforeCharacter: first) ? " " : ""
        let nextIsWord = after?.first.map { $0.isLetter || $0.isNumber } ?? false
        let trailing = nextIsWord && !last.isWhitespace ? " " : ""
        return leading + text + trailing
    }

    /// Makes the first letter a capital where a sentence starts: in an empty field, on a new line, and after
    /// ".", "!" or "?".
    ///
    /// Only a plain lowercase word changes, so "iPhone" and "parseDate()" stay as they are.
    public static func capitalizingSentenceStart(_ text: String, before: String?) -> String {
        guard startsSentence(after: before ?? ""), let first = text.first else { return text }
        var word = text.prefix { !$0.isWhitespace }
        while let last = word.last, last.isPunctuation { word.removeLast() }
        guard !word.isEmpty, word.allSatisfy({ $0.isLowercase || $0 == "'" || $0 == "’" || $0 == "-" }) else {
            return text
        }
        return first.uppercased() + text.dropFirst()
    }

    /// - Parameter needsSpace: false for a text that brings its own space along, as a dictation does. For a key, the
    ///   letter right behind a full stop belongs to it, as in "3.5" and "example.org".
    static func startsSentence(after before: String, needsSpace: Bool = false) -> Bool {
        var rest = Substring(before)
        var hasSpace = false
        // The full stop may be inside a quotation or a bracket. One that opens, or an emoji, is no first word.
        while let last = rest.last, last.isWhitespace || last.surroundsWords {
            if last.isNewline { return true }
            if last.isWhitespace { hasSpace = true }
            rest.removeLast()
        }
        guard let last = rest.last else { return true }
        guard hasSpace || !needsSpace else { return false }
        if last == "!" || last == "?" { return true }
        // "e.g." and "3 p.m." are no ends of sentences more often than they are.
        return last == "." && !rest.dropLast().reversed().prefix { !$0.isWhitespace }.contains(".")
    }

    /// Fits a copy in at the cursor. The user knows what he copied, so its letters are never changed.
    ///
    /// - Parameters:
    ///   - isProse: whether the field is for sentences. In any other field, such as one for a web address or a code, a
    ///     space that nobody copied would be a mistake.
    ///   - returnActs: whether Return sends or searches there.
    public static func pasted(
        _ text: String, before: String?, after: String?, isProse: Bool, returnActs: Bool
    ) -> String {
        let text = returnActs ? onOneLine(text) : text
        return isProse ? fit(text, before: before, after: after) : text
    }

    /// Replaces line breaks with spaces, for a field where Return would send or search.
    public static func onOneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    static let closingMarks: Set<Character> = [
        ".", ",", "!", "?", ";", ":", "…", ")", "]", "}", "”", "’",
    ]
    /// Characters that the next word attaches to, as in "(note", "@name" and "docs/file".
    private static let attachingMarks: Set<Character> = [
        "(", "[", "{", "“", "‘", "/", "\\", "@", "#", "_",
    ]
    private static let straightQuotes: Set<Character> = ["\"", "'", "`"]

    private static func needsSpace(after before: String, beforeCharacter next: Character) -> Bool {
        guard let last = before.last else { return false }
        if last.isWhitespace || next.isWhitespace || closingMarks.contains(next) { return false }
        if attachingMarks.contains(last) { return false }
        if straightQuotes.contains(last) {
            // A straight quote opens a quotation at the start of the text or after a space.
            let opens = before.dropLast().last?.isWhitespace ?? true
            return !opens
        }
        return true
    }
}

/// Which letters a field wants as capitals. iOS has the same four.
public enum Capitals: Equatable, Sendable {
    case none, words, sentences, all

    /// What shift does by itself before the next key.
    ///
    /// - Parameter before: the text before the cursor. Nil if nobody knows it, and then only a field that wants all
    ///   letters as capitals gets one.
    func shift(after before: String?) -> ShiftState.Mode {
        if self == .all { return .nextLetter }
        guard let before else { return .off }
        let isFirstLetter =
            switch self {
            case .none, .all: false
            case .sentences: InsertionSpacing.startsSentence(after: before, needsSpace: true)
            case .words: before.last { !$0.surroundsWords }?.isWhitespace ?? true
            }
        return isFirstLetter ? .nextLetter : .off
    }
}

extension Character {
    /// A quotation mark, a bracket or an emoji. It stands around words, and is neither a word nor the end of a sentence.
    fileprivate var surroundsWords: Bool {
        "\"'“”‘’„«»()[]{}¿¡".contains(self) || isPicture
    }

    /// An emoji. A digit is none, although Unicode has emoji that begin with one. A few hands and people are signs until
    /// something behind them asks for a picture: a mark, or a skin tone in its place.
    var isPicture: Bool {
        guard let first = unicodeScalars.first?.properties else { return false }
        return first.isEmojiPresentation
            || first.isEmoji
                && unicodeScalars.dropFirst().contains { $0 == "\u{FE0F}" || $0.properties.isEmojiModifier }
    }
}
