import Foundation
import Testing

@testable import EzraFormatting

/// The word lists that the keyboard ships. Tests with made-up lists would not show what the user sees.
let vocabulary: Vocabulary = {
    let folder = URL(filePath: #filePath).appending(path: "../../../../../Keyboard/EzraKeyboard/Words")
        .standardized
    func read(_ name: String) -> Data { try! Data(contentsOf: folder.appending(path: name)) }
    return Vocabulary(words: read("words.txt"), nextWords: read("next-words.txt"))
}()

/// Answers like iOS: it knows rare words, and returns completions by the alphabet.
private actor Checker: SpellingChecker {
    private static let words = [
        "cogent", "hipster", "hipster's", "hipsters", "teak", "tomahawk", "tomalley", "tomography",
        "thallium",
    ]
    private(set) var questions: [String] = []

    func isWord(_ word: String) -> Bool? {
        questions.append("isWord")
        return Self.words.contains(word.lowercased())
    }
    func completions(of word: String) -> [String] {
        questions.append("completions")
        return Self.words.filter { $0.hasPrefix(word) && $0 != word }
    }
    func guesses(for word: String) -> [String] {
        questions.append("guesses")
        return word == "entreprenuership" ? ["entrepreneurship", "entrepreneurial"] : []
    }
}

/// Rests, as iOS's checker does after a slow answer.
private struct RestingChecker: SpellingChecker {
    func isWord(_ word: String) -> Bool? { nil }
    func completions(of word: String) -> [String] { [] }
    func guesses(for word: String) -> [String] { [] }
}

private func context(
    _ before: String, after: String = "", isFinished: Bool = false, capitals: Capitals = .sentences,
    shift: ShiftState.Mode = .off
) -> WordContext? {
    WordContext(
        CursorContext(before: before, after: after, field: nil), isFinished: isFinished,
        capitals: capitals, shift: shift)
}

private func suggestions(_ context: WordContext?, personal: PersonalWords = .init()) async throws
    -> Suggestions
{
    var suggester = WordSuggester(vocabulary: vocabulary)
    suggester.personal = personal
    return await suggester.suggestions(for: try #require(context), asking: Checker())
}

/// Left, middle, right, as the user reads them.
private func shown(_ context: WordContext?, personal: PersonalWords = .init()) async throws -> [String] {
    try await suggestions(context, personal: personal).places(hasOffer: false).map {
        guard let word = $0 else { return "" }
        return word.kind == .typed(isKnown: false) ? "“\(word.text)”" : word.text
    }
}

struct SuggestedWordsWhileTypingTests {
    /// Catches a list that is searched wrongly, a rare word in front of a common one, and a mistake that is not
    /// recognised or that finds the wrong word. Each stands in the middle of a sentence.
    @Test(arguments: [
        // Completions
        ("tomor", "tomorrow"), ("becau", "because"), ("th", "that"), ("wha", "what"), ("som", "some"),
        ("imp", "important"), ("frie", "friends"), ("plea", "please"), ("tha", "that"), ("wou", "would"),
        ("mee", "meet"), ("sched", "schedule"), ("fav", "favorite"), ("tonig", "tonight"),
        ("ques", "question"),
        // Two letters in the wrong order
        ("teh", "the"), ("adn", "and"), ("waht", "what"), ("jsut", "just"), ("thier", "their"),
        ("freind", "friend"), ("wierd", "weird"), ("recieve", "receive"), ("beleive", "believe"),
        ("hwo", "how"), ("becuase", "because"), ("taht", "that"), ("thsi", "this"),
        // A letter too many, too few or next to the right one
        ("tomorow", "tomorrow"), ("tommorow", "tomorrow"), ("untill", "until"), ("definately", "definitely"),
        ("seperate", "separate"), ("neccessary", "necessary"), ("tge", "the"), ("helllo", "hello"),
        ("helo", "hello"),
        ("meetign", "meeting"), ("wuth", "with"), ("goverment", "government"), ("occured", "occurred"),
        // Apostrophes and capitals
        ("im", "I'm"), ("ive", "I've"), ("dont", "don't"), ("cant", "can't"), ("wont", "won't"),
        ("thats", "that's"),
        ("its", "it's"), ("ill", "I'll"), ("didnt", "didn't"), ("youre", "you're"), ("i", "I"),
        ("monday", "Monday"), ("iphone", "iPhone"),
        // A space too few
        ("alot", "a lot"), ("thankyou", "thank you"), ("aswell", "as well"),
        // Too rare for the list, so iOS knows it
        ("hipst", "hipster"), ("entreprenuership", "entrepreneurship"),
    ])
    func theBestGuessIsInTheMiddle(typed: String, meant: String) async throws {
        #expect(try await shown(context("so " + typed))[1] == meant)
    }

    /// Catches an alphabetical order: "thallium" and "tomahawk" in front of what people write.
    @Test(arguments: ["th", "tom", "tha", "te", "co", "s"])
    func rareWordsNeverComeFirst(typed: String) async throws {
        let words = try await suggestions(context("so " + typed)).words.filter { $0.kind == .word }
        #expect(words.count == 2)
        for word in words { #expect(try #require(vocabulary.word(WordContext.key(word.text))).level > 70) }
    }

    /// Catches a word that iOS does not know without quotation marks, and a rare but right word that is corrected.
    @Test func whatWasTypedStaysOnTheLeft() async throws {
        #expect(try await shown(context("so teh"))[0] == "“teh”")
        #expect(try await shown(context("so the")) == ["the", "they", "there"])
        #expect(try await shown(context("a cogent"))[1] == "cogent")
        let words = try await suggestions(context("a cogent")).words
        #expect(words.map(\.kind) == [.typed(isKnown: true), .next, .next])
    }

    /// Catches a correction that looks like a completion: only a correction gets its line.
    @Test func aCorrectionSaysSo() async throws {
        for (typed, isCorrection) in [("teh", true), ("im", true), ("tomor", false), ("the", false)] {
            let best = try #require(try await suggestions(context("so " + typed)).words.first)
            #expect((best.kind == .correction) == isCorrection, "\(typed)")
        }
    }

    /// Catches "well" that always becomes "we'll", and the other way round: that "we'll" cannot be reached at all.
    @Test(arguments: [("well", "we'll"), ("were", "we're"), ("hell", "he'll")])
    func aWordThatMayHaveLostAnApostropheKeepsBothMeanings(typed: String, other: String) async throws {
        let words = try await suggestions(context("so " + typed)).words
        #expect(words.contains { $0.text == other && $0.kind == .word })
        #expect(words.contains { $0.text == typed })
    }

    /// Catches a dictionary that ignores the sentence.
    @Test(arguments: [
        ("how a", "are"), ("in th", "the"), ("so th", "that"), ("good mor", "morning"), ("good n", "night"),
        ("thank y", "you"),
        ("looking f", "for"),
    ])
    func theWordInFrontCounts(text: String, best: String) async throws {
        #expect(try await shown(context(text))[1] == best)
    }

    /// Catches suggestions that lose the capital, or that write "Iphone".
    @Test func capitalsFollowWhatWasTyped() async throws {
        #expect(try await shown(context("so Tomor"))[1] == "Tomorrow")
        #expect(try await shown(context("so TOMOR"))[1] == "TOMORROW")
        #expect(try await shown(context("Tomor"))[1] == "Tomorrow")
        #expect(try await shown(context("tomor"))[1] == "Tomorrow", "a sentence starts here")
        #expect(try await shown(context("tomor", capitals: .none))[1] == "tomorrow")
        #expect(try await shown(context("Iphon"))[1] == "iPhone")
        #expect(try await shown(context("so I'"))[1] == "I'm", "one capital is no caps lock")
        #expect(try await shown(context("so I’L"))[1] == "I'LL")
        #expect(
            try await shown(context("so මම")) == ["and", "“මම”", "the"], "these letters have no capitals")
        #expect(try await shown(context("see you Tomorrow"))[0...1] == ["morning", "Tomorrow"])
    }

    /// Catches a keyboard that offers words nobody wants to see on it, or calls them mistakes.
    @Test func swearWordsAreNeitherOfferedNorWrong() async throws {
        #expect(vocabulary.word("shit")?.level == 0)
        #expect(try await shown(context("oh shi")).allSatisfy { !$0.lowercased().hasPrefix("shit") })
        let words = try await suggestions(context("oh shit")).words
        #expect(words.first?.kind == .typed(isKnown: true))
    }

    /// Catches a name that iOS supplied and that is not used, or that is called wrong.
    @Test func namesAndReplacementsOfTheUserCount() async throws {
        let personal = PersonalWords([
            (typed: "zaphiro", text: "Zaphiro"), (typed: "omw", text: "On my way!"),
            (typed: "two words", text: "No"),
            (typed: "", text: "No"),
        ])
        #expect(try await shown(context("so zaph"), personal: personal) == ["“zaph”", "Zaphiro", "and"])
        #expect(
            try await shown(context("so zaphiro"), personal: personal)[0...1] == ["“zaphiro”", "Zaphiro"])
        #expect(
            try await suggestions(context("so Zaphiro"), personal: personal).words[0].kind
                == .typed(isKnown: true))
        #expect(try await shown(context("so omw"), personal: personal)[1] == "On my way!")
    }

    /// Catches a friend called Will who turns up each time the user writes "will".
    @Test func aNameThatIsAlsoAWordChangesNothing() async throws {
        let personal = PersonalWords([(typed: "will", text: "Will"), (typed: "may", text: "May")])
        for text in ["I wil", "I will", "you may", "you ma"] {
            #expect(try await shown(context(text), personal: personal) == shown(context(text)), "\(text)")
        }
    }

    /// Catches an empty place, or the same word twice, whatever stands before the cursor.
    @Test(arguments: [
        "", " ", "h", "xqzt", "Hello", "Hello ", "Hello, ", "10", "10 ", "a\n", "well-kno", "john@gma", "'",
        "don’",
        "I don’t", "naïv", "🙂", "🙂 ", "нет", "x" + String(repeating: "y", count: 60),
    ])
    func thereAreAlwaysThreeDifferentWords(text: String) async throws {
        let words = try await shown(context("Yes. " + text))
        #expect(words.count == 3 && !words.contains("") && Set(words).count == 3, "\(words)")
    }

    /// Catches a friend's name that is called a mistake and turned into another word, only because nobody was asked.
    @Test func whileTheCheckerRestsNothingIsCalledAMistake() async throws {
        func found(_ text: String) async throws -> Suggestions {
            await WordSuggester(vocabulary: vocabulary)
                .suggestions(for: try #require(context(text)), asking: RestingChecker())
        }
        let name = try await found("Hi John").words
        #expect(name.first == SuggestedWord(text: "John", kind: .typed(isKnown: nil), atCursor: "John"))
        #expect(!name.contains { $0.kind == .correction })
        // What the list knows by itself stays.
        #expect(try await found("so tomor").words.first?.text == "tomorrow")
        #expect(try await found("so dont").words.first?.text == "don't")
        #expect(try await found("Hi John").isUnsure, "to be asked again after the rest")
        #expect(try await found("so tomorrow").isUnsure == false)
        #expect(try await suggestions(context("so teh")).isUnsure == false)
    }

    /// Catches a lookup that keeps the main thread busy: iOS's checker works there, and most words do not need it.
    @Test func theCheckerIsAskedOnlyWhatTheListCannotSay() async throws {
        func questions(_ text: String) async throws -> [String] {
            let checker = Checker()
            _ = await WordSuggester(vocabulary: vocabulary)
                .suggestions(for: try #require(context(text)), asking: checker)
            return await checker.questions
        }
        #expect(try await questions("so the") == [])
        #expect(try await questions("so ") == [])
        #expect(try await questions("so tomor") == ["isWord"])
        #expect(try await questions("so xqzt") == ["isWord", "completions", "guesses"])
    }
}

struct NextWordTests {
    /// Catches a sentence that starts in lowercase, a word in front that is not seen, and one that is seen although a
    /// comma or a new line stands between.
    @Test(arguments: [
        ("", ["I", "Thanks", "The"]), ("Yes. ", ["I", "Thanks", "The"]), ("Yes.\n", ["I", "Thanks", "The"]),
        ("Let me ", ["see", "know", "check"]), ("how are ", ["we", "you", "things"]),
        ("On my ", ["phone", "way", "own"]),
        ("I am online ", ["for", "and", "is"]),
        ("we have 10 ", ["days", "minutes", "pm"]), ("Well, ", ["but", "and", "I"]),
        ("the zyzzyva ", ["the", "and", "to"]),
    ])
    func followTheWordsBefore(text: String, words: [String]) async throws {
        #expect(try await shown(context(text)) == words)
    }

    /// Catches a dictation that is corrected, and one after which its last word is offered again.
    @Test func afterADictationOnlyTheNextWordsAreOffered() async throws {
        let found = try await suggestions(context("see you tomorrow", isFinished: true))
        #expect(found.words.map(\.text) == ["morning", "at", "is"])
        #expect(found.places(hasOffer: true).map { $0?.text } == [nil, "morning", "at"])
        #expect(try await suggestions(context("That is all.", isFinished: true)).words[0].text == "Thanks")
    }

    @Test func shiftIsForTheNextWordToo() async throws {
        #expect(try await shown(context("Let me ", shift: .nextLetter)) == ["See", "Know", "Check"])
        #expect(try await shown(context("Let me ", shift: .locked)) == ["SEE", "KNOW", "CHECK"])
        // Shift that is on by itself, in a field that wants only capitals, and one that the user has taken back.
        let codes = context("Let me ", capitals: .all, shift: .nextLetter)
        #expect(try await shown(codes) == ["SEE", "KNOW", "CHECK"])
        #expect(try await shown(context("", capitals: .none)) == ["I", "thanks", "the"])
    }

    /// Catches a list with a typing mistake, or with a word that must not be brought up.
    @Test func everyNextWordIsAWordOfTheList() throws {
        for key in ["i", "the", "you", "how_are", "thank_you", "^", "*", ",", "0", "good", "monday"] {
            let words = vocabulary.followers(of: [key])
            #expect(words.count >= 3, "\(key)")
            for word in words {
                #expect(vocabulary.word(WordContext.key(word)).map { $0.level > 0 } == true, "\(word)")
            }
        }
    }

    /// Catches a word with a curly apostrophe that is called a mistake, or "corrected" to the same word with a straight one.
    @Test(arguments: ["I’m", "don’t", "hipster’s"])
    func aCurlyApostropheIsNoMistake(word: String) async throws {
        let words = try await suggestions(context("so \(word)")).words
        #expect(words.contains { $0.text == word && $0.kind == .typed(isKnown: true) })
        #expect(words.allSatisfy { $0.kind != .correction })
        #expect(words.count { $0.text.replacing("’", with: "'") == word.replacing("’", with: "'") } == 1)
    }

    /// Catches a straight apostrophe between curly ones, a changed address, and what was typed in another form.
    @Test func suggestedWordsHaveTheApostrophesOfTheKeys() async throws {
        let words = try await suggestions(context("so dont")).withCurlyApostrophes.words
        #expect(words[0].text == "don’t")
        let begun = Suggestions(words: [SuggestedWord(text: "don't", kind: .word, atCursor: "don’")])
        let edit = begun.withCurlyApostrophes.words[0].edit(
            at: CursorContext(before: "so don’", after: "", field: nil))
        #expect(edit?.deletions == 0 && edit?.insertion == "t ")
        let others = Suggestions(words: [
            SuggestedWord(text: "o'b@example.org", kind: .word, atCursor: "ob"),
            SuggestedWord(text: "o'b", kind: .typed(isKnown: false), atCursor: "o'b"),
        ])
        #expect(others.withCurlyApostrophes == others)
    }

    /// Catches a word that would have to change text after the cursor, or that would replace a selection.
    @Test func nothingIsOfferedInsideAWordOrWithASelection() {
        #expect(context("wo", after: "rld") == nil)
        #expect(context("wo", after: " rld") != nil)
        #expect(context("so ", after: "it is") != nil)
        #expect(WordContext(CursorContext(before: "a ", after: "", hasSelection: true, field: nil)) == nil)
    }
}

struct SuggestedWordEditTests {
    private func edit(_ word: SuggestedWord, _ before: String, _ after: String = "") -> SuggestedWord.Edit? {
        word.edit(at: CursorContext(before: before, after: after, field: nil))
    }
    /// What the field holds after a tap, with "|" for the cursor.
    private func tapped(_ word: SuggestedWord, _ before: String, _ after: String = "") -> String? {
        edit(word, before, after).map {
            let text = before.dropLast($0.deletions) + $0.insertion
            return text + after.prefix($0.steps) + "|" + after.dropFirst($0.steps)
        }
    }
    private let tomorrow = SuggestedWord(text: "tomorrow", kind: .word, atCursor: "tomor")
    private let the = SuggestedWord(text: "the", kind: .correction, atCursor: "teh")
    private let next = SuggestedWord(text: "morning", kind: .next, atCursor: "")

    /// Catches a word that is added to what was typed instead of replacing it, and a missing or a second space.
    @Test func aTapReplacesTheWordAndTypesASpace() {
        #expect(tapped(tomorrow, "See you tomor") == "See you tomorrow |")
        #expect(tapped(the, "in teh") == "in the |")
        #expect(edit(tomorrow, "See you tomor") == .init(deletions: 0, insertion: "row ", steps: 0))
        #expect(edit(the, "in teh") == .init(deletions: 2, insertion: "he ", steps: 0))
        let typed = SuggestedWord(text: "teh", kind: .typed(isKnown: false), atCursor: "teh")
        #expect(edit(typed, "in teh") == .init(deletions: 0, insertion: " ", steps: 0))
        #expect(tapped(SuggestedWord(text: "I’m", kind: .word, atCursor: "i"), "so i") == "so I’m |")
    }

    /// Catches a deletion or a space on the wrong side of the cursor.
    @Test func theTextAfterTheCursorStays() {
        #expect(tapped(tomorrow, "See you tomor", " then") == "See you tomorrow |then")
        #expect(tapped(tomorrow, "See you tomor", ".") == "See you tomorrow|.")
        #expect(tapped(tomorrow, "See you tomor", "\nBye") == "See you tomorrow |\nBye")
        #expect(tapped(next, "good ", "all") == "good morning |all")
        #expect(edit(tomorrow, "tomor", "row") == nil)
    }

    /// Catches "goodmorning", "good  morning" and "( morning".
    @Test func theNextWordGetsASpaceInFrontWhereOneIsMissing() {
        #expect(tapped(next, "good ") == "good morning |")
        #expect(tapped(next, "Hello,") == "Hello, morning |")
        #expect(tapped(next, "(") == "(morning |")
        #expect(
            tapped(SuggestedWord(text: "morning", kind: .next, atCursor: "good"), "good") == "good morning |")
    }

    /// Catches a tap in the moment before the words have caught up with the keys: it must not eat another word.
    @Test func aWordThatIsAMomentOldStillFitsOrDoesNothing() {
        #expect(tapped(tomorrow, "See you tomo") == "See you tomorrow |")
        #expect(tapped(tomorrow, "See you tomorr") == "See you tomorrow |")
        #expect(tapped(next, "good mo") == "good morning |")
        #expect(edit(next, "good id") == nil)
        #expect(edit(tomorrow, "See you ") == nil)
        #expect(edit(tomorrow, "See you when") == nil)
        #expect(
            tomorrow.edit(at: CursorContext(before: "tomor", after: "", hasSelection: true, field: nil))
                == nil)
    }

    /// Catches "tomorrow ." and two spaces, and a space of the user that disappears.
    @Test func theAutomaticSpaceMakesWay() {
        /// What the last of these keys finds, after a word was tapped.
        func meeting(_ keys: Key..., before: String = "tomorrow ", steps: Int = 0) -> AutomaticSpace.Meeting {
            var space = AutomaticSpace(
                after: .init(deletions: 0, insertion: steps == 0 ? "row " : "row", steps: steps),
                before: "see tomor")
            return keys.map { space.meets($0, before: before) }.last ?? .nothing
        }
        #expect(meeting(.character(".")) == .hasToGo)
        #expect(meeting(.character("?")) == .hasToGo)
        #expect(meeting(.space) == .isAlreadyThere)
        #expect(meeting(.character("a")) == .nothing)
        #expect(meeting(.character("(")) == .nothing)
        #expect(meeting(.layer(.numbers), .character(".")) == .hasToGo, "the full stop is behind 123")
        // Only the first key that types something.
        #expect(meeting(.space, .character(".")) == .nothing)
        #expect(meeting(.delete, .space) == .nothing)
        #expect(meeting(.character("."), before: "see ") == .nothing, "the cursor has moved")
        #expect(meeting(.character("."), before: "row ", steps: 1) == .nothing, "the space was the user's")
        // The rest of the word counts, also when it was complete and the tap typed only the space.
        #expect(meeting(.character("."), before: "narrow ") == .nothing, "another word")
        func afterABareSpace(_ before: String) -> AutomaticSpace.Meeting {
            var space = AutomaticSpace(after: .init(deletions: 0, insertion: " ", steps: 0), before: "in teh")
            return space.meets(.space, before: before)
        }
        #expect(afterABareSpace("in teh ") == .isAlreadyThere)
        #expect(afterABareSpace("elsewhere ") == .nothing)
        // iOS may show less of the text in front than before.
        #expect(afterABareSpace("teh ") == .isAlreadyThere)
        var corrected = AutomaticSpace(after: .init(deletions: 2, insertion: "he ", steps: 0), before: "teh")
        #expect(corrected.meets(.space, before: "the ") == .isAlreadyThere)
        var none = AutomaticSpace()
        #expect(none.meets(.space, before: "tomorrow ") == .nothing)
    }
}

struct LookupTurnTests {
    /// Catches two lookups at once, and a result that belongs to an older text.
    @Test func oneLookupAtATimeAndNoOldResults() {
        var turn = LookupTurn()
        #expect(turn.textChanged() == true)
        #expect(turn.textChanged() == false, "one runs already")
        turn.willRead()
        #expect(turn.textChanged() == false)
        #expect(turn.finish() == .startOver)
        turn.willRead()
        #expect(turn.finish() == .show)
        #expect(turn.textChanged() == true, "the next key starts one again")
    }

    /// Catches a checker that may hold up every key on a slow phone, and one that is put aside for nothing.
    @Test func aSlowCheckerRests() {
        var pace = CheckerPace()
        #expect(pace.wait(at: 0) == 0)
        pace.answered(from: 1, to: 1.1)
        #expect(pace.wait(at: 1.1) == 0, "it loaded its dictionary, which happens once")
        pace.answered(from: 10, to: 10.003)
        #expect(pace.wait(at: 10.003) == 0)
        pace.answered(from: 20, to: 20.1)
        #expect(abs(pace.wait(at: 21) - 1.1) < 0.001)
        #expect(pace.wait(at: 22.2) == 0)
    }
}

struct SortedLinesTests {
    private func lines(_ text: String) -> SortedLines { SortedLines(Data(text.utf8)) }

    /// Catches a search that misses the first or the last line, or stops at a key that only starts the same.
    @Test func findsEveryLine() {
        let list = lines("# A remark\n# Another\na 1\nan 2\nand 3 And\nand's 4\ncafé 5\nzoo 6")
        for (key, value) in ["a": "1", "an": "2", "and": "3 And", "and's": "4", "café": "5", "zoo": "6"] {
            #expect(list.value(for: key) == value)
        }
        for key in ["", "#", "0", "ab", "andy", "zo", "zoos", "zz"] { #expect(list.value(for: key) == nil) }
        var found: [String] = []
        list.forEachLine(startingWith: "an") { found.append(String(decoding: $0, as: UTF8.self)) }
        #expect(found == ["an 2", "and 3 And", "and's 4"])
        #expect(lines("").value(for: "a") == nil)
        #expect(lines("# Only a remark").value(for: "a") == nil)
    }

    /// Catches a list that is not sorted as the search expects. Words would then be missing at random.
    @Test(arguments: ["words.txt", "next-words.txt"])
    func theListsAreSorted(name: String) throws {
        let folder = URL(filePath: #filePath).appending(path: "../../../../../Keyboard/EzraKeyboard/Words")
            .standardized
        let text = try String(contentsOf: folder.appending(path: name), encoding: .utf8)
        let keys = text.split(separator: "\n").drop { $0.hasPrefix("# ") }.map { $0.prefix { $0 != " " } }
        #expect(keys.count > 5_000)
        for (first, second) in zip(keys, keys.dropFirst())
        where !first.utf8.lexicographicallyPrecedes(second.utf8) {
            Issue.record("\(first) comes before \(second)")
        }
    }
}
