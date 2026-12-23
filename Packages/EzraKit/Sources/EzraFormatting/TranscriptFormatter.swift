import Foundation

/// Turns Whisper's raw text into the text to insert. The same input always gives the same output.
public struct TranscriptFormatter: Sendable {
    public struct Options: Equatable, Sendable {
        public var removesFillers: Bool

        public init(removesFillers: Bool) {
            self.removesFillers = removesFillers
        }

        /// For AI prompts: drops "um", "uh" and "erm".
        public static let prompt = Options(removesFillers: true)
        /// Keeps the speaker's wording.
        public static let dictation = Options(removesFillers: false)
    }

    private let options: Options
    private let glossary: Glossary

    public init(options: Options, glossary: Glossary = .empty) {
        self.options = options
        self.glossary = glossary
    }

    public func format(_ rawText: String) -> String {
        var text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        // Fillers go first, so that "um new line" is a command and "whisper um kit" can match the glossary.
        if options.removesFillers {
            text = FillerRemover.removeFillers(from: text)
        }
        // A line break that the user asked for may stay at the end, so only spaces are trimmed after this.
        text = SpokenCommands.apply(to: text)
        text = glossary.apply(to: text)
        return text.trimmingCharacters(in: .whitespaces)
    }
}
