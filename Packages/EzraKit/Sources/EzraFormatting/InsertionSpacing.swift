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

    /// Replaces line breaks with spaces, for a field where Return would send or search.
    public static func onOneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    private static let closingMarks: Set<Character> = [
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
