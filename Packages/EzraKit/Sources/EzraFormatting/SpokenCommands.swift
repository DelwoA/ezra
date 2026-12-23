import Foundation

/// Turns "new line" and "new paragraph" into line breaks. English only.
enum SpokenCommands {
    /// A command stands alone between pauses, which Whisper writes as punctuation. "Add a new line of code"
    /// has no pause and stays. The match includes the punctuation that Whisper added after the command.
    private static let command = try! NSRegularExpression(
        pattern:
            #"(?<=^|[.,;:!?…\n])[ \t]*new[ \t-]?(line|paragraph)[ \t]*(?:[.,;:!?…]+|$|(?=\n))"#,
        options: .caseInsensitive)

    /// A pause before the command, and not part of the sentence. A full stop or question mark stays.
    private static let pauses: Set<Character> = [",", ";"]

    static func apply(to text: String) -> String {
        var output = ""
        var position = text.startIndex
        for match in command.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text), let kind = Range(match.range(at: 1), in: text)
            else { continue }
            append(text[position..<range.lowerBound], to: &output)
            while let last = output.last, isBlank(last) || pauses.contains(last) { output.removeLast() }
            output += text[kind].lowercased() == "line" ? "\n" : "\n\n"
            position = range.upperBound
        }
        append(text[position...], to: &output)
        return output
    }

    /// Text after a line break starts without a space.
    private static func append(_ piece: Substring, to output: inout String) {
        output += output.last == "\n" ? piece.drop(while: isBlank) : piece
    }

    private static func isBlank(_ character: Character) -> Bool {
        character == " " || character == "\t"
    }
}
