import Testing

@testable import EzraFormatting

@Suite struct InsertionSpacingTests {
    @Test(
        arguments: [
            ("Hello", nil, nil, "Hello"),
            ("Hello", "", "", "Hello"),
            ("world", "Hello", nil, " world"),
            ("world", "Hello ", nil, "world"),
            ("world", "Hello\n", nil, "world"),
            ("Next", "Done.", nil, " Next"),
            (", please", "Yes", nil, ", please"),
            ("note", "(", nil, "note"),
            ("name", "Ask @", nil, "name"),
            ("file", "docs/", nil, "file"),
            ("quoted", "He said \"", nil, "quoted"),
            ("quoted", "\"", nil, "quoted"),
            ("then", "He said \"no\"", nil, " then"),
            ("big", "a ", "house", "big "),
            ("big", "a ", " house", "big"),
            ("big", "a ", ".", "big"),
            ("line\n", "", "next", "line\n"),
            ("", "Hello", "world", ""),
        ] as [(String, String?, String?, String)])
    func fitsTheText(text: String, before: String?, after: String?, expected: String) {
        #expect(InsertionSpacing.fit(text, before: before, after: after) == expected)
    }
}

@Suite struct LastInsertionTests {
    private func insertion(_ text: String) -> LastInsertion {
        var insertion = LastInsertion()
        insertion.record(text)
        return insertion
    }

    @Test func deletesExactlyWhatWasInserted() {
        #expect(insertion(" world").deletionCount(contextBeforeCursor: "Hello world") == 6)
        #expect(insertion("Hi 👩‍💻").deletionCount(contextBeforeCursor: "Hi 👩‍💻") == 4, "one delete per emoji")
    }

    @Test(arguments: ["Hello world!", "Hello worl", "", nil] as [String?])
    func refusesWhenTheTextChanged(context: String?) {
        #expect(insertion(" world").deletionCount(contextBeforeCursor: context) == nil)
    }

    @Test func acceptsTheVisibleEndOfALongText() {
        let long = insertion("A first sentence. And a second one.")
        #expect(long.deletionCount(contextBeforeCursor: "And a second one.") == 35)
        #expect(long.deletionCount(contextBeforeCursor: "one.") == nil, "too short to be sure")
    }

    @Test func worksOnceAndOnlyForTheLatestInsertion() {
        var insertion = insertion("first")
        insertion.record("second")
        #expect(insertion.deletionCount(contextBeforeCursor: "first") == nil)
        #expect(insertion.deletionCount(contextBeforeCursor: "second") == 6)
        insertion.clear()
        #expect(insertion.deletionCount(contextBeforeCursor: "second") == nil)
    }

    @Test func insertingNothingLeavesNothingToUndo() {
        var insertion = insertion("first")
        insertion.record("")
        #expect(insertion.text == nil)
        #expect(insertion.deletionCount(contextBeforeCursor: "first") == nil)
    }
}
