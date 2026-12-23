import Foundation

/// Removes "um", "uh" and "erm", with the commas and spaces that belonged to them. English only.
enum FillerRemover {
    /// Whole words only, so "umbrella" and "uh-huh" stay. "UM" in capitals is more likely an abbreviation.
    private static let filler = try! NSRegularExpression(
        pattern: #"(?<![\p{L}\p{N}_'’-])(?:[Uu]m|[Uu]h|[Ee]rm)(?![\p{L}\p{N}_'’-])"#)

    private static let sentenceEnds: Set<Character> = [".", "!", "?", "…"]
    private static let closingMarks: Set<Character> = sentenceEnds.union([",", ";", ":", ")"])

    static func removeFillers(from text: String) -> String {
        var text = text
        while let match = filler.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
            let range = Range(match.range, in: text)
        {
            text = removing(range, from: text)
        }
        return text
    }

    private static func removing(_ range: Range<String.Index>, from text: String) -> String {
        var before = text[..<range.lowerBound]
        while let last = before.last, last == " " || last == "\t" { before.removeLast() }
        var after = text[range.upperBound...].drop(while: isBlank)

        // "I want, um, a view": both commas belong to the filler.
        // "First, um second": the comma belongs to the sentence.
        let hadCommaAfter = after.first == ","
        if hadCommaAfter {
            after = after.dropFirst().drop(while: isBlank)
        }
        let nothingFollows = after.first.map { sentenceEnds.contains($0) || $0.isNewline } ?? true
        if before.last == ",", hadCommaAfter || nothingFollows {
            before.removeLast()
        }

        let startsSentence = before.last.map { sentenceEnds.contains($0) || $0.isNewline } ?? true
        if startsSentence {
            // "Um. Next": the full stop has no sentence left to end.
            after = after.drop(while: sentenceEnds.contains).drop(while: isBlank)
            if text[range].first?.isUppercase == true {
                return join(before, capitalizingFirstWord(of: after))
            }
        }
        return join(before, String(after))
    }

    private static func isBlank(_ character: Character) -> Bool {
        character == " " || character == "\t"
    }

    /// Leaves words that already contain a capital alone, so "iPhone" does not become "IPhone".
    private static func capitalizingFirstWord(of text: Substring) -> String {
        let word = text.prefix(while: \.isLetter)
        guard let first = word.first, !word.contains(where: \.isUppercase) else { return String(text) }
        return first.uppercased() + text.dropFirst()
    }

    private static func join(_ before: Substring, _ after: String) -> String {
        guard let last = before.last, let next = after.first else { return before + after }
        let needsSpace = !last.isWhitespace && !next.isWhitespace && !closingMarks.contains(next)
        return before + (needsSpace ? " " : "") + after
    }
}
