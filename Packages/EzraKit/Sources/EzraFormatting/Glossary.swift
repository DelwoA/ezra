import Foundation

/// The user's own spellings: what Whisper writes, and what it should be.
public struct Glossary: Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public let spoken: String
        public let replacement: String

        public init(spoken: String, replacement: String) {
            self.spoken = spoken
            self.replacement = replacement
        }
    }

    public enum ValidationError: Error, Equatable {
        case emptySpoken
        case emptyReplacement(spoken: String)
        /// Two entries match the same words.
        case duplicate(spoken: String)
    }

    public static let empty = Glossary()

    private let replacements: [String: String]
    private let pattern: NSRegularExpression?

    private init() {
        replacements = [:]
        pattern = nil
    }

    public init(entries: [Entry]) throws(ValidationError) {
        var replacements: [String: String] = [:]
        for entry in entries {
            let key = Self.key(for: entry.spoken)
            guard !key.isEmpty else { throw .emptySpoken }
            guard !entry.replacement.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw .emptyReplacement(spoken: entry.spoken)
            }
            guard replacements.updateValue(entry.replacement, forKey: key) == nil else {
                throw .duplicate(spoken: entry.spoken)
            }
        }
        self.replacements = replacements
        pattern = replacements.isEmpty ? nil : Self.pattern(for: Array(replacements.keys))
    }

    /// Replaces whole words in one pass, so a replacement is never replaced again.
    public func apply(to text: String) -> String {
        guard let pattern else { return text }
        var output = ""
        var position = text.startIndex
        for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text),
                let replacement = replacements[Self.key(for: String(text[range]))]
            else { continue }
            output += text[position..<range.lowerBound]
            output += replacement
            position = range.upperBound
        }
        return output + text[position...]
    }

    /// Case does not matter, and a space matches a hyphen.
    private static func key(for spoken: String) -> String {
        spoken.lowercased()
            .split(whereSeparator: { $0.isWhitespace || $0 == "-" })
            .joined(separator: " ")
    }

    private static func pattern(for keys: [String]) -> NSRegularExpression {
        let alternatives =
            keys
            // The longest entry comes first, so "swift ui kit" wins over "swift ui". The second rule only
            // keeps the order the same on every run.
            .sorted { ($0.count, $1) > ($1.count, $0) }
            .map { key in
                key.split(separator: " ")
                    .map { NSRegularExpression.escapedPattern(for: String($0)) }
                    .joined(separator: #"[ \t-]+"#)
            }
            .joined(separator: "|")
        let word = #"[\p{L}\p{N}_]"#
        // Every key is escaped, so the pattern is always valid.
        return try! NSRegularExpression(
            pattern: "(?<!\(word))(?:\(alternatives))(?!\(word))", options: .caseInsensitive)
    }
}
