/// Curly quotes and dashes, as Apple's keyboard types them.
public struct SmartPunctuation: Equatable, Sendable {
    static let enDash: Character = "\u{2013}"
    static let emDash: Character = "\u{2014}"

    public let hasQuotes: Bool
    public let hasDashes: Bool

    public init(hasQuotes: Bool, hasDashes: Bool) {
        self.hasQuotes = hasQuotes
        self.hasDashes = hasDashes
    }

    /// Whether this can change what a key types. Asking the field costs time, and almost no key needs that.
    public static func mayChange(_ text: String) -> Bool { ["\"", "'", "-"].contains(text) }

    /// What a key types here.
    ///
    /// - Parameters:
    ///   - key: what it types without this.
    ///   - before: the text before the cursor. Nil if there is none, or if nobody knows it.
    /// - Returns: also how many characters before the cursor go: the first hyphen of two.
    public func typed(_ key: String, before: String?) -> (text: String, deletions: Int) {
        let before = before ?? ""
        switch key {
        case "\"" where hasQuotes: return (Self.opens("“", after: before.last) ? "“" : "”", 0)
        case "'" where hasQuotes: return (Self.opens("‘", after: before.last) ? "‘" : "’", 0)
        case "-" where hasDashes && before.last == "-":
            let front = before.dropLast().last
            // Hyphens that were there already, as in a line of them.
            guard front != "-" else { return (key, 0) }
            return (String(front?.isNumber == true ? Self.enDash : Self.emDash), 1)
        default: return (key, 0)
        }
    }

    private static func opens(_ quote: Character, after last: Character?) -> Bool {
        guard let last else { return true }
        // One kind inside the other.
        if last == "“" || last == "‘" { return last != quote }
        return last.isWhitespace || ["(", "[", "{", "-", enDash, emDash].contains(last)
    }
}

extension String {
    /// With straight apostrophes, as the word lists have them.
    var withStraightApostrophes: String { replacing("’", with: "'").replacing("‘", with: "'") }
}
