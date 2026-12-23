import EzraFormatting
import Testing

@Suite struct GlossaryTests {
    private func glossary(_ entries: KeyValuePairs<String, String>) throws -> Glossary {
        try Glossary(entries: entries.map { .init(spoken: $0.key, replacement: $0.value) })
    }

    @Test(arguments: [
        ("use whisper kit now", "use WhisperKit now"),
        ("use Whisper Kit.", "use WhisperKit."),
        ("use whisper-kit now", "use WhisperKit now"),
        ("whisper kit's API", "WhisperKit's API"),
        ("whisper kits", "whisper kits"),
        ("mywhisper kit", "mywhisper kit"),
        ("whisper\nkit", "whisper\nkit"),
    ])
    func matchesWholeWords(text: String, expected: String) throws {
        #expect(try glossary(["whisper kit": "WhisperKit"]).apply(to: text) == expected)
    }

    @Test func theLongestEntryWins() throws {
        let glossary = try glossary(["swift": "Swift", "swift ui": "SwiftUI", "swift ui kit": "SwiftUIKit"])
        #expect(glossary.apply(to: "swift, swift ui and swift ui kit") == "Swift, SwiftUI and SwiftUIKit")
    }

    @Test func replacementsAreNotReplacedAgain() throws {
        #expect(try glossary(["a b": "b c", "b c": "a b"]).apply(to: "a b, b c") == "b c, a b")
    }

    @Test func symbolsAreNotTreatedAsPatterns() throws {
        let glossary = try glossary(["c++": "C++", "node.js": "Node.js", "cost": #"$1 \0"#])
        #expect(glossary.apply(to: "c++ and node.js, not nodexjs") == "C++ and Node.js, not nodexjs")
        #expect(glossary.apply(to: "cost") == #"$1 \0"#)
    }

    @Test func handlesTextOutsideASCII() throws {
        let glossary = try glossary(["zoe": "Zoë", "über": "Uber"])
        #expect(glossary.apply(to: "👩‍💻 zoe took an ÜBER 🎉") == "👩‍💻 Zoë took an Uber 🎉")
        #expect(glossary.apply(to: "zoeë") == "zoeë")
    }

    @Test func rejectsEntriesThatCannotWork() {
        #expect(throws: Glossary.ValidationError.emptySpoken) { try glossary([" - ": "x"]) }
        #expect(throws: Glossary.ValidationError.emptyReplacement(spoken: "x")) { try glossary(["x": " "]) }
        #expect(throws: Glossary.ValidationError.duplicate(spoken: "Whisper-Kit")) {
            try glossary(["whisper kit": "A", "Whisper-Kit": "B"])
        }
    }

    @Test func anEmptyGlossaryChangesNothing() throws {
        #expect(Glossary.empty.apply(to: "as is") == "as is")
        #expect(try Glossary(entries: []).apply(to: "as is") == "as is")
    }
}
