import Foundation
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

@Suite struct SentenceStartTests {
    @Test(
        arguments: [
            ("hello there", nil, "Hello there"),
            ("hello", "", "Hello"),
            ("hello", "Done. ", "Hello"),
            ("hello", "Done.", "Hello"),
            ("hello", "Really?", "Hello"),
            ("hello", "He said \"no.\" ", "Hello"),
            ("hello", "A line\n", "Hello"),
            // A quotation that opens or an emoji is no first word.
            ("hello", "Done. (", "Hello"), ("hello", "Done. 😀 ", "Hello"), ("hello", "Yes 😀 ", "hello"),
            ("don't", nil, "Don't"),
            ("well, yes", nil, "Well, yes"),
            ("über", nil, "Über"),
            // In the middle of a sentence nothing changes.
            ("hello", "and ", "hello"),
            ("Hello", "and ", "Hello"),
            ("hello", "Yes, ", "hello"),
            ("cats", "Animals, e.g. ", "cats"),
            // Names and code keep their form.
            ("iPhone sales", nil, "iPhone sales"),
            ("parseDate() is slow", nil, "parseDate() is slow"),
            ("user_id", nil, "user_id"),
            ("3 apples", nil, "3 apples"),
            ("", nil, ""),
            ("\n", nil, "\n"),
        ] as [(String, String?, String)])
    func startsWithACapitalOnlyWhereASentenceDoes(text: String, before: String?, expected: String) {
        #expect(InsertionSpacing.capitalizingSentenceStart(text, before: before) == expected)
    }
}

@Suite struct OneLineTests {
    @Test(arguments: [("One.\n\nTwo.", "One. Two."), ("One.\n", "One."), ("\n", ""), ("One", "One")])
    func aLineBreakCannotPressReturn(text: String, expected: String) {
        #expect(InsertionSpacing.onOneLine(text) == expected)
    }
}

@Suite struct PastedTextTests {
    private func pasted(
        _ text: String, before: String? = nil, after: String? = nil, isProse: Bool = true,
        returnActs: Bool = false
    ) -> String {
        InsertionSpacing.pasted(
            text, before: before, after: after, isProse: isProse, returnActs: returnActs)
    }

    /// Catches three taps that glue three copies together, a space too much, and a letter that changed.
    @Test func copiesAreWordsApartInASentence() {
        var field = ""
        for copy in ["see", "the notes", "(draft)", ", please"] { field += pasted(copy, before: field) }
        #expect(field == "see the notes (draft), please")
        #expect(pasted("two", before: "one ", after: "three") == "two ")
        #expect(pasted("iPhone", before: "Done. ") == "iPhone")
        #expect(pasted("line\nline") == "line\nline")
    }

    /// Catches a space in a web address or a code.
    @Test func inOtherFieldsACopyStaysAsItIs() {
        #expect(pasted("path", before: "example.org", after: "x", isProse: false) == "path")
        #expect(pasted("a\nb", before: "x", isProse: false) == "a\nb")
    }

    /// Catches a copy that sends a message, or searches, before the user presses Return.
    @Test(arguments: [true, false])
    func aCopyCannotPressReturn(isProse: Bool) {
        #expect(pasted("one\ntwo\n", isProse: isProse, returnActs: true) == "one two")
    }
}

@Suite struct LastInsertionTests {
    private let field = UUID()

    private func context(_ before: String?, _ after: String? = nil, selection: Bool = false) -> CursorContext
    {
        CursorContext(before: before, after: after, hasSelection: selection, field: field)
    }

    private func insertion(_ text: String, before: String? = nil, after: String? = nil) -> LastInsertion {
        var insertion = LastInsertion()
        insertion.record(text, insertedAt: context(before, after))
        return insertion
    }

    @Test func deletesExactlyWhatWasInserted() {
        #expect(insertion(" world", before: "Hello").deletionCount(in: context("Hello world")) == 6)
        #expect(insertion("Hi 👩‍💻").deletionCount(in: context("Hi 👩‍💻")) == 4, "one delete per emoji")
        #expect(insertion("a", before: "x", after: "z").deletionCount(in: context("xa", "z")) == 1)
    }

    @Test(arguments: ["Hello world!", "Hello worl", "Goodbye world", "", nil] as [String?])
    func refusesWhenTheTextChanged(before: String?) {
        #expect(insertion(" world", before: "Hello").deletionCount(in: context(before)) == nil)
    }

    @Test func refusesAtAnotherPlaceWithTheSameText() {
        // "ha" was typed before "ha", and then the cursor moved to the end.
        let insertion = insertion("ha", after: "ha")
        #expect(insertion.deletionCount(in: context("ha", "ha")) == 2)
        #expect(insertion.deletionCount(in: context("haha")) == nil)
        // The same words in another field.
        let elsewhere = CursorContext(before: "ha", after: "ha", field: UUID())
        #expect(insertion.deletionCount(in: elsewhere) == nil)
    }

    @Test func refusesWhenTheFieldIsUnknown() {
        let unknown = CursorContext(before: "word", after: nil, field: nil)
        var insertion = LastInsertion()
        insertion.record("word", insertedAt: CursorContext(before: nil, after: nil, field: nil))
        #expect(insertion.deletionCount(in: unknown) == nil)
    }

    /// Catches a keyboard that stands still while it deletes thousands of characters, one after the other.
    @Test func aLongCopyCannotBeUndone() {
        let longest = String(repeating: "a", count: 2_000)
        var insertion = LastInsertion()
        insertion.recordCopy(longest, insertedAt: context(nil))
        #expect(insertion.deletionCount(in: context(longest)) == 2_000)
        insertion.recordCopy(longest + "a", insertedAt: context(longest))
        #expect(insertion.isEmpty, "the one before must not be undone instead")
    }

    @Test func refusesWithASelection() {
        // Delete would remove the selection first.
        #expect(insertion("word").deletionCount(in: context("word", selection: true)) == nil)
    }

    @Test func acceptsTheVisibleEndOfALongText() {
        let long = insertion("A first sentence. And a second one.", before: "Intro. ")
        #expect(long.deletionCount(in: context("And a second one.")) == 35)
        #expect(long.deletionCount(in: context("one.")) == nil, "too short to be sure")
        #expect(long.deletionCount(in: context("Older. Intro. A first sentence. And a second one.")) == 35)
    }

    @Test func survivesItsOwnChangeButNoOther() {
        var insertion = insertion(" world", before: "Hello")
        // iOS reports the insertion while it still shows the old text.
        insertion.contextChanged(to: CursorContext(before: nil, after: nil, field: nil))
        insertion.contextChanged(to: context("Hello"))
        #expect(insertion.deletionCount(in: context("Hello world")) == 6)
        insertion.contextChanged(to: context("Hello world"))
        #expect(!insertion.isEmpty, "a second report without a change is harmless")
        insertion.contextChanged(to: context("Hello world!"))
        #expect(insertion.isEmpty)
        #expect(insertion.deletionCount(in: context("Hello world")) == nil, "it does not come back")
    }

    @Test func worksOnceAndOnlyForTheLatestInsertion() {
        var insertion = insertion("first")
        insertion.record("second", insertedAt: context("first"))
        #expect(insertion.deletionCount(in: context("first")) == nil)
        #expect(insertion.deletionCount(in: context("firstsecond")) == 6)
        insertion.clear()
        #expect(insertion.deletionCount(in: context("firstsecond")) == nil)
    }

    @Test func insertingNothingLeavesNothingToUndo() {
        var insertion = insertion("first")
        insertion.record("", insertedAt: context("first"))
        #expect(insertion.isEmpty)
    }
}
