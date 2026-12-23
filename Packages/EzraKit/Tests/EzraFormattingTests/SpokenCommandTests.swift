import EzraFormatting
import Testing

@Suite struct SpokenCommandTests {
    private let formatter = TranscriptFormatter(removesFillers: false)

    @Test(arguments: [
        ("First point. New line. Second point.", "First point.\nSecond point."),
        ("First point. New paragraph. Second point.", "First point.\n\nSecond point."),
        ("Eggs, new line, milk", "Eggs\nmilk"),
        ("Is it done? New line. Yes.", "Is it done?\nYes."),
        ("One. NEW LINE. Two.", "One.\nTwo."),
        ("One. Newline. Two.", "One.\nTwo."),
        ("One. New-line, two.", "One.\ntwo."),
        ("One. New line. New line. Two.", "One.\n\nTwo."),
        ("One. New line... Two.", "One.\nTwo."),
        ("One.\nNew line.\nTwo.", "One.\n\n\nTwo."),
        ("Done. New line.", "Done.\n"),
        ("New line. Then this.", "\nThen this."),
        ("New paragraph", "\n\n"),
    ])
    func aCommandBetweenPausesBecomesABreak(raw: String, expected: String) {
        #expect(formatter.format(raw) == expected)
    }

    @Test(arguments: [
        "Add a new line of code.",
        "Add a new line.",
        "Start a new paragraph here, please.",
        "The new line is long.",
        "New line breaks look odd.",
        "New lines, please.",
        "Insert \"new line\" between them.",
        "Brand new, line by line.",
        "This is a new-line character.",
        "Renew. Line up.",
    ])
    func wordsInsideASentenceStay(text: String) {
        #expect(formatter.format(text) == text)
    }

    @Test func aFillerBeforeACommandDoesNotHideIt() {
        let raw = "First. Um new line. Second."
        #expect(TranscriptFormatter(removesFillers: true).format(raw) == "First.\nSecond.")
        #expect(formatter.format(raw) == raw, "with the switch off the wording stays")
    }

    @Test func theGlossaryWorksNextToABreak() throws {
        let glossary = try Glossary(entries: [.init(spoken: "swift ui", replacement: "SwiftUI")])
        let formatter = TranscriptFormatter(removesFillers: true, glossary: glossary)
        #expect(formatter.format("Use swift ui. New line. Swift UI rocks.") == "Use SwiftUI.\nSwiftUI rocks.")
    }
}
