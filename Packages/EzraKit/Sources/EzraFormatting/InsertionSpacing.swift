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

    static func startsSentence(after before: String) -> Bool {
        var rest = Substring(before)
        while let last = rest.last, last.isWhitespace {
            if last.isNewline { return true }
            rest.removeLast()
        }
        // The full stop may be inside a quotation or a bracket.
        while let last = rest.last, ["\"", "'", "”", "’", ")", "]"].contains(last) { rest.removeLast() }
        guard let last = rest.last else { return true }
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
