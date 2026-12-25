import Foundation
import Testing

@testable import EzraFormatting

/// Knows no word, so every one that no list has looks wrong.
struct StrictChecker: SpellingChecker {
    func isWord(_ word: String) -> Bool? { false }
    func completions(of word: String) -> [String] { [] }
    func guesses(for word: String) -> [String] { [] }
}

/// The bar of somebody who has written before.
private func suggestions(
    _ text: String, with memory: Memory?, isQuiet: Bool = false, personal: PersonalWords = .init(),
    shift: ShiftState.Mode = .off
) async throws -> Suggestions {
    var suggester = WordSuggester(vocabulary: vocabulary)
    suggester.memory = memory
    suggester.personal = personal
    let context = WordContext(CursorContext(before: text, after: "", field: nil), shift: shift)
    return await suggester.suggestions(for: try #require(context), isQuiet: isQuiet, asking: StrictChecker())
}

/// From left to right.
private func places(_ text: String, with memory: Memory?, isQuiet: Bool = false) async throws -> [String] {
    try await suggestions(text, with: memory, isQuiet: isQuiet).places(hasOffer: false).map { $0?.text ?? "" }
}

@Suite struct LearnedWordsTests {
    private var writer = MemoryWriter()

    /// Catches a bar that changes before anything was learned.
    @Test func withoutWordsNothingChanges() async throws {
        for text in ["", "see you tomor", "teh", "dont", "good ", "kohomada", "I'll be th"] {
            let before = try await suggestions(text, with: nil)
            #expect(try await suggestions(text, with: Memory()) == before, "\(text)")
        }
    }

    /// Catches a name that has to be typed to its end for ever, that is underlined as a mistake, or that is offered
    /// before it was used twice.
    @Test mutating func aLearnedWordIsOfferedAndIsNoMistake() async throws {
        try writer.type("so Zanthe came", times: 1)
        #expect(try await places("with zan", with: writer.memory).contains("Zanthe") == false)
        try writer.type("so Zanthe came", times: 3)
        let memory = try writer.memory
        #expect(try await places("with zan", with: memory).contains("Zanthe"))
        let shown = try await suggestions("with Zanthe", with: memory).words
        #expect(shown.contains { $0.text == "Zanthe" && $0.kind == .typed(isKnown: true) })
        // "zanthe" lacks its capital.
        #expect(try await places("with zanthe", with: memory).contains("Zanthe"))
    }

    /// Catches a learned slip that is written in place of the word that was meant, and a learned word that is written
    /// over by a likely English one.
    @Test mutating func aCorrectionOfALearnedWordStandsAside() async throws {
        #expect(try await suggestions("see you tomorow", with: writer.memory).words[0].kind == .correction)
        try writer.type("so tomorow then", times: 4)
        let words = try await suggestions("see you tomorow", with: writer.memory).words
        #expect(words[0].kind == .typed(isKnown: true))
        #expect(words.contains { $0.text == "tomorrow" && $0.kind == .word })
    }

    /// Catches names that speech recognition has invented.
    @Test mutating func aWordThatWasOnlyHeardIsNotOffered() async throws {
        try writer.say("so Zanthe came", times: 4)
        #expect(try await places("with zan", with: writer.memory).contains("Zanthe") == false)
        let typed = try await suggestions("with Zanthe", with: writer.memory).words
        #expect(typed.contains { $0.kind == .typed(isKnown: false) })
        try writer.yours.confirm(try #require(try writer.item("Zanthe")))
        #expect(try await places("with zan", with: writer.memory).contains("Zanthe"))
    }

    /// Catches a word that the user has added and that does not come, or that comes with each letter.
    @Test mutating func whatTheUserAddsComesFirst() async throws {
        try writer.yours.add("Thandeka")
        #expect(try await places("th", with: writer.memory)[1] == "Thandeka")
        #expect(try await places("t", with: writer.memory).contains("Thandeka") == false)
        try writer.yours.add("Tharindu", isPinned: true)
        #expect(try await places("t", with: writer.memory)[1] == "Tharindu")
        #expect(try await places("thx", with: writer.memory).contains("Tharindu") == false)
    }

    /// Catches a forgotten word that English, a pair or the checker brings back.
    @Test mutating func aForgottenWordIsNowhere() async throws {
        try writer.type("the meeting room", times: 3)
        #expect(try await places("the mee", with: writer.memory).contains("meeting"))
        #expect(try await places("so the ", with: writer.memory).contains("meeting"))
        let item = try #require(try writer.memory.items(with: vocabulary).first { $0.text == "meeting" })
        writer.yours.forget(item)
        let memory = try writer.memory
        for text in ["mee", "meetin", "the mee", "so the "] {
            #expect(try await places(text, with: memory).contains("meeting") == false, "\(text)")
        }
    }

    /// Catches a corrected word that is still offered as it was.
    @Test mutating func aCorrectedWordIsOfferedAsItIsNow() async throws {
        try writer.type("so zantha came", times: 3)
        try writer.correct("zantha", to: "Zanthe")
        let places = try await places("with zan", with: writer.memory)
        #expect(places.contains("Zanthe") && !places.contains("zantha"))
    }

    /// Catches the old spelling that counts as right because it was used so often, and one that iOS or the word list would
    /// correct to something else.
    @Test mutating func theOldSpellingIsAMistake() async throws {
        try writer.type("so tomorow zantha came", times: 4)
        #expect(
            try await suggestions("so zantha", with: writer.memory).words[0].kind == .typed(isKnown: true))
        try writer.correct("zantha", to: "Zanthe")
        let words = try await suggestions("so zantha", with: writer.memory).words
        #expect(words[0].text == "Zanthe" && words[0].kind == .correction)
        #expect(words.contains { $0.kind == .typed(isKnown: false) })
        try writer.correct("tomorow", to: "Tomoro")
        #expect(try await places("so tomorow", with: writer.memory)[1] == "Tomoro")
    }

    /// Catches a word that was corrected into two, and that the bar writes without their capitals.
    @Test mutating func aWordCanBecomeTwo() async throws {
        try writer.type("so zanthemay came", times: 4)
        try writer.correct("zanthemay", to: "Zanthe May")
        #expect(try await suggestions("so zanthemay", with: writer.memory).words[0].text == "Zanthe May")
        #expect(try writer.item("Zanthe May") != nil)
    }

    /// Catches the same inside a longer text, on the page and in the bar.
    @Test mutating func twoWordsKeepTheirCapitalsInAPhrase() async throws {
        try writer.type("back to newtown again", times: 8)
        try writer.correct("newtown", to: "New Town")
        #expect(try writer.item("back to New Town") != nil && writer.item("to New Town again") != nil)
        #expect(
            try await suggestions("back to ", with: writer.memory).phrase?.text == "New Town again")
    }

    /// Some apps make two characters of an "é". Catches a word that is only known in one of the two forms, itself and in
    /// front of another.
    @Test mutating func anAccentHasTwoForms() async throws {
        try writer.type("so zanthé kohomada", times: 4)
        for name in ["zanth\u{E9}", "zanthe\u{301}"] {
            let words = try await suggestions("so \(name)", with: writer.memory).words
            #expect(words.contains { $0.kind == .typed(isKnown: true) }, "\(name.utf8.count)")
            #expect(try await places("so \(name) ", with: writer.memory).contains("kohomada"))
        }
    }

    /// Speech recognition writes "garden" for a name. Catches an English word that is called a mistake because of it.
    @Test mutating func anEnglishWordIsNoMistake() async throws {
        try writer.say("call garden now", times: 4)
        try writer.correct("garden", to: "Gaarden")
        let words = try await suggestions("the garden", with: writer.memory).words
        #expect(words.contains { $0.kind == .typed(isKnown: true) })
        #expect(words.contains { $0.text == "Gaarden" && $0.kind == .word } && words[0].text != "Gaarden")
    }

    /// Catches a quiet bar that stays empty although the user's own words are known, and English that comes back in.
    @Test mutating func inAnotherLanguageItIsTheOnlyHelp() async throws {
        #expect(try await places("oya ", with: writer.memory, isQuiet: true) == ["", "", ""])
        try writer.type("oya kohomada machan", times: 5)
        try writer.type("oya koheda", times: 3)
        let memory = try writer.memory
        #expect(try await places("oya ", with: memory, isQuiet: true).prefix(2) == ["koheda", "kohomada"])
        #expect(try await places("oya koh", with: memory, isQuiet: true)[1] == "koh", "what was typed stays")
        #expect(try await places("oya koh", with: memory, isQuiet: true).contains("kohomada"))
        // Where nothing says what comes next, the words that he uses most.
        #expect(try await places("", with: memory, isQuiet: true).contains("Oya"))
    }

    /// Catches a text replacement that no longer shows what the next space will write.
    @Test mutating func aReplacementStaysInTheMiddle() async throws {
        try writer.type("so omwani then", times: 4)
        let personal = PersonalWords([("omw", "On my way!")])
        let words = try await suggestions("omw", with: writer.memory, isQuiet: true, personal: personal).words
        #expect(words[0].text == "On my way!")
    }

    /// Catches the same if the user always wants another word first, or wants to see none of the words in it.
    @Test mutating func nothingHidesWhatTheNextSpaceWrites() async throws {
        let personal = PersonalWords([("omw", "On my way")])
        try writer.yours.add("omwega", isPinned: true)
        #expect(try await suggestions("so om", with: writer.memory).words[0].text == "omwega")
        #expect(
            try await suggestions("so omw", with: writer.memory, personal: personal).words[0].text
                == "On my way")
        try writer.yours.add("way")
        writer.yours.forget(try #require(try writer.item("way")))
        #expect(
            try await suggestions("so omw", with: writer.memory, personal: personal).words[0].text
                == "On my way")
    }
}

@Suite struct LearnedPhrasesTests {
    private var writer = MemoryWriter()

    /// The right place.
    private func phrase(after text: String, shift: ShiftState.Mode = .off) async throws -> SuggestedWord? {
        let shown = try await suggestions(text, with: writer.memory, shift: shift)
        #expect(shown.phrase == nil || shown.places(hasOffer: false)[2] == shown.phrase)
        return shown.phrase
    }

    private func tapped(_ word: SuggestedWord, behind text: String) -> String? {
        word.edit(at: CursorContext(before: text, after: "", field: nil)).map {
            text.dropLast($0.deletions) + $0.insertion
        }
    }

    /// Catches a phrase that comes after one word, too early, with letters that do not fit, or whose tap doubles what is
    /// there already.
    @Test mutating func aPhraseIsOfferedAfterTwoWords() async throws {
        try writer.type("velvet thunder over mountains", times: 4)
        #expect(try await phrase(after: "velvet thunder ") == nil, "twice is not enough")
        try writer.type("velvet thunder over mountains", times: 2)
        #expect(try await phrase(after: "velvet ") == nil)
        let offer = try #require(try await phrase(after: "so velvet thunder "))
        #expect(offer.text == "over mountains")
        #expect(offer.kind == .next)
        #expect(tapped(offer, behind: "so velvet thunder ") == "so velvet thunder over mountains ")
        // Behind the second word without a space, and inside the third.
        for text in ["so velvet thunder", "so velvet thunder ov"] {
            let offer = try #require(try await phrase(after: text))
            #expect(tapped(offer, behind: text) == "so velvet thunder over mountains ")
        }
        #expect(tapped(offer, behind: "so velvet thunder o") == "so velvet thunder over mountains ")
        #expect(try await phrase(after: "so velvet thunder om") == nil)
        #expect(try await phrase(after: "velvet, thunder ") == nil)
        #expect(try await phrase(after: "velvet thunder. ") == nil)
        #expect(try await phrase(after: "VELVET THUNDER ", shift: .locked)?.text == "OVER MOUNTAINS")
    }

    /// Catches a phrase that comes although the words mostly go on in another way.
    @Test mutating func itFollowsInHalfOfTheCases() async throws {
        try writer.type("velvet thunder over mountains", times: 5)
        try writer.type("velvet thunder", times: 12)
        #expect(try await phrase(after: "velvet thunder ") == nil)
        try writer.type("velvet thunder over", times: 12)
        #expect(try await phrase(after: "velvet thunder ")?.text == "over")
    }

    /// The file still has it until the next save. Catches a forgotten phrase, or a phrase with a forgotten word, that is
    /// offered until then.
    @Test(arguments: ["thunder over mountains", "mountains"])
    mutating func aForgottenPhraseIsNotOffered(text: String) async throws {
        try writer.type("velvet thunder over mountains", times: 8)
        #expect(try await phrase(after: "velvet thunder ")?.text == "over mountains")
        writer.yours.forget(try #require(try writer.item(text)))
        #expect(try await phrase(after: "velvet thunder ")?.text != "over mountains")
        #expect(writer.lines(with: "velvet thunder over mountains", in: writer.typed).count == 1)
    }

    /// Catches a phrase of the user that is counted like any other, and one that he has forgotten.
    @Test mutating func whatTheUserAddsComesAfterOneWord() async throws {
        try writer.yours.add("greetings from Zanthe's garden")
        #expect(try await phrase(after: "greetings ")?.text == "from Zanthe's garden")
        #expect(try await phrase(after: "greetings from za")?.text == "Zanthe's garden")
        #expect(try await phrase(after: "greetings from zanthe's garden ") == nil)
        writer.yours.forget(try #require(try writer.item("greetings from Zanthe's garden")))
        #expect(try await phrase(after: "greetings ") == nil)
    }

    /// Catches a phrase that pushes the emoji away, and one that hides Undo or the best guess.
    @Test mutating func theEmojiKeepsItsPlace() async throws {
        try writer.yours.add("check the oven")
        var shown = try await suggestions("check", with: writer.memory)
        let phrase = try #require(shown.phrase)
        #expect(shown.places(hasOffer: true) == [nil, shown.words[0], phrase])
        shown.emoji = [
            SuggestedEmoji(
                emoji: Emoji(text: "✅", takesTone: false), text: "✅", name: "check", isDictated: false)
        ]
        #expect(shown.places(hasOffer: false)[2] == nil)
    }

    /// Catches an apostrophe in a phrase that does not look like the ones that the keys type.
    @Test mutating func itHasTheApostrophesOfTheField() async throws {
        try writer.yours.add("see you at Zanthe's")
        #expect(
            try await suggestions("see ", with: writer.memory).withCurlyApostrophes.phrase?.text
                == "you at Zanthe’s")
    }

    /// Catches words that are not one behind the other, and the first word of a cut text.
    @Test func onlyWordsThatBelongTogetherBegin() throws {
        func words(_ text: String) throws -> [String] {
            try #require(WordContext(CursorContext(before: text, after: "", field: nil))).phrase
        }
        #expect(try words("Let me kn") == ["let", "me"])
        #expect(try words("Let me ") == ["let", "me"])
        #expect(try words("one two three four five s") == ["two", "three", "four", "five"])
        #expect(try words("one two. three f") == ["three"])
        #expect(try words("one 2 three f") == ["three"])
        #expect(try words("one\nthree f") == ["three"])
        #expect(try words("one  t") == [])
        #expect(try words("one, t") == [])
        #expect(try words("") == [])
        let long = String(repeating: "abcdefgh", count: 20)
        #expect(try words(long + " two t") == ["two"])
    }
}
