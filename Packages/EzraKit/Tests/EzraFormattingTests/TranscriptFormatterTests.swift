import EzraFormatting
import Testing

@Suite struct TranscriptFormatterTests {
    private let prompt = TranscriptFormatter(options: .prompt)

    @Test(arguments: [
        ("Um, create a SwiftUI view.", "Create a SwiftUI view."),
        ("I want, um, a new view.", "I want a new view."),
        ("I want um a new view.", "I want a new view."),
        ("First, um second.", "First, second."),
        ("Add a test, uh.", "Add a test."),
        ("It works. Um. Now ship it.", "It works. Now ship it."),
        ("It works. Erm, now ship it.", "It works. Now ship it."),
        ("Um... okay", "Okay"),
        ("um, uh, erm, go", "go"),
        ("Um, iPhone support", "iPhone support"),
        ("Line one\nUm, line two", "Line one\nLine two"),
        ("Line one, um\nline two", "Line one\nline two"),
        ("Is it done, um?", "Is it done?"),
        ("Um.", ""),
    ])
    func promptModeRemovesFillers(raw: String, expected: String) {
        #expect(prompt.format(raw) == expected)
    }

    @Test(arguments: [
        "Open the umbrella.",
        "Uh-huh, that works.",
        "She studies at UM.",
        "I like it, you know.",
        "Rename um_count to total.",
        "A plain sentence, with a comma.",
    ])
    func promptModeKeepsRealWords(text: String) {
        #expect(prompt.format(text) == text)
    }

    @Test func dictationModeKeepsTheWording() {
        let formatter = TranscriptFormatter(options: .dictation)
        #expect(formatter.format("  Um, I think, uh, yes. \n") == "Um, I think, uh, yes.")
    }

    @Test func bothModesUseTheGlossary() throws {
        let glossary = try Glossary(entries: [.init(spoken: "whisper kit", replacement: "WhisperKit")])
        let raw = "Um, use whisper um kit"
        #expect(TranscriptFormatter(options: .prompt, glossary: glossary).format(raw) == "Use WhisperKit")
        #expect(
            TranscriptFormatter(options: .dictation, glossary: glossary).format("Um, use whisper kit")
                == "Um, use WhisperKit")
    }

    @Test(arguments: ["", "   \n "])
    func silenceGivesNoText(raw: String) {
        #expect(prompt.format(raw).isEmpty)
    }
}
