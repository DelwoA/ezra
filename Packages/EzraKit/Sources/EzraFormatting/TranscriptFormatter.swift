import Foundation

/// Turns Whisper's raw text into the text to insert. The same input always gives the same output.
public struct TranscriptFormatter: Sendable {
    private let removesFillers: Bool
    private let glossary: Glossary

    /// `removesFillers` drops "um", "uh" and "erm". Without it, the wording stays as spoken.
    public init(removesFillers: Bool, glossary: Glossary = .empty) {
        self.removesFillers = removesFillers
        self.glossary = glossary
    }

    public func format(_ rawText: String) -> String {
        var text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        // Fillers go first, so that "um new line" is a command and "whisper um kit" can match the glossary.
        if removesFillers {
            text = FillerRemover.removeFillers(from: text)
        }
        // A line break that the user asked for may stay at the end, so only spaces are trimmed after this.
        text = SpokenCommands.apply(to: text)
        text = glossary.apply(to: text)
        return text.trimmingCharacters(in: .whitespaces)
    }
}
