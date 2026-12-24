import Foundation

/// As much of a text as there is room for, cut between two words.
public enum Excerpt {
    public enum Part: Sendable {
        /// "Hi all, thanks for the …"
        case beginning
        /// "… because his train only"
        case end
    }

    /// - Parameter fits: whether this much has room. What is shorter must fit too.
    /// - Returns: the whole text in one paragraph if it fits, and nothing if not even one word does.
    public static func of(_ text: String, _ part: Part, fits: (String) -> Bool) -> String {
        let text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !text.isEmpty, !fits(text) else { return text }
        let words = LiveWords.words(of: text)
        // The largest number of words that fits is in this range, and all of them are too many.
        var (fitting, tooMany) = (0, words.count)
        while tooMany - fitting > 1 {
            let count = (fitting + tooMany) / 2
            if fits(cut(text, words, part, count)) { fitting = count } else { tooMany = count }
        }
        return fitting == 0 ? "" : cut(text, words, part, fitting)
    }

    private static func cut(_ text: String, _ words: [Substring], _ part: Part, _ count: Int) -> String {
        switch part {
        case .beginning:
            let start = text[..<words[count - 1].endIndex]
            // "lunch. …" looks like a mistake.
            return start.trimmingSuffix(in: [".", ","]) + " …"
        case .end:
            return "… " + text[words[words.count - count].startIndex...]
        }
    }
}

extension Substring {
    fileprivate func trimmingSuffix(in characters: Set<Character>) -> String {
        guard let last, characters.contains(last) else { return String(self) }
        return dropLast().trimmingSuffix(in: characters)
    }
}
