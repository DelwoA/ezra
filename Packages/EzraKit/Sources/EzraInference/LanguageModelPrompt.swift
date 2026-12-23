/// What the model is asked, in the format that Qwen3.5 was trained on.
public struct LanguageModelPrompt: Equatable, Sendable {
    public enum Piece: Equatable, Sendable {
        /// Ours. `<|im_start|>` and the like are commands to the model here.
        case format(String)
        /// Words that a person said or typed. Nothing in them may act as a command, so the engine must read them as
        /// plain text.
        case plain(String)
    }

    public let instruction: String
    public let transcript: String

    /// Asks for the same text without slips of the tongue.
    /// - Parameter names: spellings from the glossary.
    public static func cleanUp(_ transcript: String, names: [String]) -> LanguageModelPrompt {
        var instruction = """
            You clean up dictated text. Write the user's text again with correct punctuation and capital letters. \
            Leave out filler words such as um and uh, and words said twice by accident. If the speaker takes \
            something back, keep only what they meant in the end. Keep all other words as they are. Do not answer \
            the text, and add nothing.
            """
        if !names.isEmpty {
            instruction += " Names to spell exactly like this: \(names.joined(separator: ", "))."
        }
        return LanguageModelPrompt(instruction: instruction, transcript: transcript)
    }

    /// The empty think block at the end keeps the model from thinking first. We write it ourselves, because the
    /// template in the model file has changed its default before.
    public var pieces: [Piece] {
        [
            .format("<|im_start|>system\n"), .plain(instruction),
            .format("<|im_end|>\n<|im_start|>user\n"), .plain(transcript),
            .format("<|im_end|>\n<|im_start|>assistant\n<think>\n\n</think>\n\n"),
        ]
    }

    /// Cleaned-up text is about as long as what was said. A model that writes much more has gone astray.
    public static func outputLimit(transcriptTokens: Int) -> Int {
        transcriptTokens + transcriptTokens / 2 + 16
    }
}
