import Foundation
import Testing

@testable import EzraFormatting

/// Knows no word that is not in the list of the keyboard, apart from these.
private struct Checker: SpellingChecker {
    var words: Set<String> = ["Colombo", "cogent"]
    var isResting = false

    func isWord(_ word: String) -> Bool? { isResting ? nil : words.contains(word) }
    func completions(of word: String) -> [String] { [] }
    func guesses(for word: String) -> [String] { [] }
}

/// Follows a text as the keyboard does.
struct Writer {
    var language = OtherLanguage()
    var suggester = WordSuggester(vocabulary: vocabulary)
    fileprivate var checker = Checker()

    /// Shows a text with the cursor at its end, and returns the words above the keys.
    @discardableResult
    mutating func shows(_ text: String, hasText: Bool = false) async throws -> Suggestions {
        let context = try #require(
            WordContext(CursorContext(before: text, after: "", field: nil), hasText: hasText))
        for word in language.follow(context) { await judge(word) }
        let words = await suggester.suggestions(for: context, isQuiet: language.isQuiet, asking: checker)
        if !context.typed.isEmpty { await judge(context.typed) }
        return words
    }

    /// Writes a message word by word, and sends it without a space at the end.
    mutating func sends(_ message: String) async throws {
        try await shows("")
        var text = ""
        for word in message.split(separator: " ") {
            try await shows(text + word)
            text += word + " "
        }
        try await shows(String(text.dropLast()))
        try await shows("")
    }

    /// Left, middle, right.
    mutating func places(_ text: String) async throws -> [String] {
        try await shows(text).places(hasOffer: false).map { $0?.text ?? "" }
    }

    mutating func isQuiet(after text: String) async throws -> Bool {
        try await shows(text)
        return language.isQuiet
    }

    private mutating func judge(_ word: String) async {
        if let isStranger = await suggester.isStranger(word, asking: checker) {
            language.judge(word, isStranger: isStranger)
        }
    }
}

struct QuietBarTests {
    /// Catches an English word in the middle of the bar behind words of another language, a guess that is lost instead
    /// of moved, and a line that calls the word a mistake.
    @Test func whatWasTypedStaysInTheMiddle() async throws {
        var writer = Writer()
        #expect(try await writer.places("so kar")[1] != "kar", "otherwise this shows nothing")
        let words = try await writer.shows("oya kohomada kar")
        #expect(words.places(hasOffer: false)[1]?.text == "kar")
        let usual = try await writer.shows("so teh").words
        let quiet = try await writer.shows("oya kohomada teh").words
        #expect(quiet[0...1].map(\.text) == ["teh", "the"])
        #expect(Set(quiet.map(\.text)).isSuperset(of: usual.filter { $0.kind != .next }.map(\.text)))
        #expect(!quiet.contains { $0.kind == .correction })
        #expect(try await writer.places("oya meeting ekata enawada mee")[0...1] == ["meet", "mee"])
    }

    /// Catches a rule that also hides the good corrections of an English message.
    @Test func englishIsAsItWas() async throws {
        var writer = Writer()
        #expect(try await writer.places("I am in teh")[1] == "the")
        #expect(try await writer.shows("I am in teh").words[0].kind == .correction)
        #expect(try await writer.places("I am in ") == ["a", "the", "my"])
    }

    /// Catches "I", "the" and "and" in places that English cannot fill.
    @Test func aQuietBarIsNotFilledWithEnglish() async throws {
        var writer = Writer()
        #expect(try await writer.places("oya kohomada ") == ["", "", ""])
        #expect(try await writer.places("oya kohomada. ") == ["", "", ""], "nor where a sentence starts")
        #expect(try await writer.places("oya kohomada xqzt") == ["", "xqzt", ""])
        #expect(try await writer.places("oya kohomada meeting ") == ["", "", ""])
    }

    /// Catches a bar that is always quiet because nobody answers, and one that stays loud when the answer comes late.
    @Test func withoutAnAnswerNobodyIsAStranger() async throws {
        var writer = Writer()
        writer.checker.isResting = true
        #expect(try await writer.isQuiet(after: "oya kohomada kar") == false)
        #expect(writer.language.isSure == false, "to be asked again")
        writer.checker.isResting = false
        #expect(try await writer.isQuiet(after: "oya kohomada kar") == true)
        #expect(writer.language.isSure)
    }

    /// Catches a word that is judged before it is finished: half a word is always strange.
    @Test func theWordAtTheCursorHasNoSay() async throws {
        var writer = Writer()
        #expect(try await writer.isQuiet(after: "see you tomor") == false)
        #expect(try await writer.isQuiet(after: "kohomada") == false)
        #expect(try await writer.isQuiet(after: "kohomada ") == true)
    }

    /// Catches a bar that stays quiet after a slip was repaired: the text counts, and not what was typed before.
    @Test func aRepairedSlipLeavesNothingBehind() async throws {
        var writer = Writer()
        #expect(try await writer.isQuiet(after: "see you tomorow ") == true)
        #expect(try await writer.isQuiet(after: "see you tomorrow ") == false)
    }

    /// Catches a single name that keeps a whole letter quiet.
    @Test func aStrangerCountsForTwentyWords() async throws {
        var writer = Writer()
        let words = Array(repeating: "and", count: 19).joined(separator: " ")
        #expect(try await writer.isQuiet(after: "kohomada \(words) ") == true)
        #expect(try await writer.isQuiet(after: "kohomada \(words) and ") == false)
    }

    /// Catches a person who writes "dont", or whose friends are in the contacts, and never gets help again.
    @Test(arguments: [
        "dont", "im", "Im", "youre", "it’s", "shit", "I", "x", "Colombo", "cogent", "Zaphiro", "zaphiro",
        "Zaphiro's",
        "omw", "කොහොමද", "für", "b4", "12kohomada", "@kohomada", "#kohomada", "kohomada.lk", "me@kohomada.lk",
        "www/kohomada", "🙂", "e.g.", String(repeating: "ab", count: 20),
    ])
    func theseAreNoStrangers(word: String) async throws {
        var writer = Writer()
        writer.suggester.personal = PersonalWords([("zaphiro", "Zaphiro"), ("omw", "On my way!")])
        #expect(try await writer.isQuiet(after: "so \(word) ") == false)
    }

    /// Catches a stranger that hides behind a mark, a capital or a new line.
    @Test(arguments: [
        "kohomada", "Kohomada", "KOHOMADA", "kohomada?", "(kohomada)", "“kohomada”", "*kohomada*",
        "ok,kohomada",
        "ok..kohomada", "ok-kohomada", "kohomada🙂", "kohomada\nso",
    ])
    func theseAre(word: String) async throws {
        var writer = Writer()
        #expect(try await writer.isQuiet(after: "so \(word) ") == true)
    }

    /// Catches a word that is cut in two where a long text is cut, and the wrong end of it.
    @Test func onlyTheLastWordsAreRead() {
        #expect(WordContext.lastWords(of: "one two, three. ") == ["one", "two", "three"])
        #expect(WordContext.lastWords(of: "") == [])
        let numbers = (1...30).map { "w" + String(repeating: "x", count: $0) }
        #expect(WordContext.lastWords(of: numbers.joined(separator: " ")) == Array(numbers.suffix(20)))
        // 500 characters begin in the middle of a word here.
        let long = Array(repeating: "wonderful", count: 60).joined(separator: " ")
        #expect(WordContext.lastWords(of: long) == Array(repeating: "wonderful", count: 20))
        #expect(WordContext.lastWords(of: String(repeating: "a", count: 499) + "b c") == ["c"])
    }
}

/// What the messages before say.
struct QuietFromBeforeTests {
    /// Catches a rule that starts from nothing with each message.
    @Test func theNextMessageStartsQuiet() async throws {
        var writer = Writer()
        try await writer.sends("oya kohomada")
        #expect(try await writer.isQuiet(after: "") == false, "two strangers can be two slips")
        try await writer.sends("mama hodin")
        #expect(try await writer.places("") == ["", "", ""])
        #expect(try await writer.places("kar")[1] == "kar")
    }

    /// Catches an English message after them that gets no help to its end.
    @Test func fourEnglishWordsBringTheUsualBarBack() async throws {
        var writer = Writer()
        try await writer.sends("oya kohomada karanne")
        #expect(try await writer.isQuiet(after: "Dear Sir I ") == true)
        #expect(try await writer.isQuiet(after: "Dear Sir I am ") == false)
        #expect(try await writer.places("Dear Sir I am in teh")[1] == "the")
    }

    /// Catches strangers that count for ever.
    @Test func twentyWordsLaterTheyAreForgotten() async throws {
        var writer = Writer()
        try await writer.sends("oya kohomada karanne")
        try await writer.sends(Array(repeating: "and", count: 17).joined(separator: " "))
        #expect(try await writer.isQuiet(after: "") == true)
        #expect(try await writer.isQuiet(after: "and ") == false, "the oldest of the 20 makes room")
    }

    /// Catches a keyboard that opens three times on the same words and takes them for new ones each time, and a letter
    /// from somebody else that counts as the user's own.
    @Test func wordsThatWereThereAlreadyDoNotCountAgain() async throws {
        var writer = Writer()
        for _ in 1...4 {
            #expect(try await writer.isQuiet(after: "oya kohomada karanne") == true)
            writer.language.endMessage()
        }
        #expect(try await writer.isQuiet(after: "") == false)
        writer.language.endMessage()
        // What is added to them does.
        try await writer.shows("oya ")
        try await writer.shows("oya kohomada karanne hodin ")
        writer.language.endMessage()
        #expect(try await writer.isQuiet(after: "") == true)
    }
}

/// iOS sometimes shows nothing for a moment although there is text.
struct BlankMomentTests {
    /// Catches one word that counts again and again because the message seems to end behind it.
    @Test func insideAMessageItChangesNothing() async throws {
        var writer = Writer()
        try await writer.shows("")
        for text in ["oya kohomada", "oya kohomada ", "oya kohomada k", "oya kohomada "] {
            try await writer.shows(text)
            try await writer.shows("", hasText: true)
        }
        #expect(try await writer.isQuiet(after: "oya kohomada ") == true)
        writer.language.endMessage()
        #expect(try await writer.isQuiet(after: "") == false, "two strangers, and not eight")
    }

    /// Catches a message that never ends because iOS still says that there is text when the app has sent it. Its words
    /// would be lost, and so would be the first one of the next message.
    @Test func behindItCanBeTheNextMessage() async throws {
        var writer = Writer()
        try await writer.shows("")
        try await writer.shows("kohomada ")
        try await writer.shows("kohomada karanne")
        try await writer.shows("", hasText: true)
        try await writer.shows("h")
        try await writer.shows("hodin")
        try await writer.shows("", hasText: true)
        try await writer.shows("w")
        #expect(writer.language.isQuiet, "three strangers in two messages")
    }

    /// Catches the strangers of an old text that count as typed here, because the cursor went into it over a moment
    /// without text.
    @Test func behindItCanBeAnOldText() async throws {
        var writer = Writer()
        try await writer.shows("")
        try await writer.shows("hello ")
        try await writer.shows("", hasText: true)
        try await writer.shows("oya kohomada karanne hodin ")
        writer.language.endMessage()
        #expect(try await writer.isQuiet(after: "") == false)
    }

    /// Catches a lookup that never comes to rest: a word that waits for the checker is still asked about.
    @Test func whatIsNotJudgedYetIsStillAskedFor() async throws {
        var writer = Writer()
        writer.checker.isResting = true
        try await writer.shows("kohomada ")
        writer.checker.isResting = false
        try await writer.shows("", hasText: true)
        #expect(writer.language.isSure)
    }
}

/// Messages of people who write their own language in English letters, with the words that the keyboard ships.
struct OtherLanguagesTests {
    private static let singlish = [
        "machan oya koheda inne", "mama gedara innawa", "heta office enawada", "ow heta udema enawa",
        "hari ehenam api kamuda", "mata badagini", "meeting eka kiyatada", "dahayata wage patan gannawa",
        "aiyo eka parakku wei", "kamak na bn ape amma kiwwa enna kiyala", "hari api passe kathakaramu",
    ]
    private static let german = [
        "kommst du heute noch vorbei", "ich weiss es noch nicht genau", "wir wollten zusammen essen gehen",
        "gerne aber erst gegen acht", "dann bis nachher",
    ]
    private static let spanish = [
        "hola como estas hoy", "muy bien gracias y tu familia", "todos estamos contentos por aqui",
        "manana vamos a la playa", "quieres venir con nosotros",
    ]
    private static let hinglish = [
        "bhai kal kya kar raha hai", "kuch nahi yaar ghar pe hoon", "chalo phir milte hain shaam ko",
        "theek hai main aata hoon", "jaldi aana warna khana khatam",
    ]

    /// Catches the fault that this is all about: an English word in the middle of the bar at the end of a word that is
    /// right. Only the first words of the first message may still get one.
    @Test(arguments: [singlish, german, spanish, hinglish])
    func theBarIsCalm(messages: [String]) async throws {
        var writer = Writer()
        var words: [String] = []
        var wrong: [Int] = []
        for message in messages {
            try await writer.shows("")
            var text = ""
            for word in message.split(separator: " ") {
                text += word
                if try await writer.shows(text).words[0].text.lowercased() != word {
                    wrong.append(words.count)
                }
                words.append(String(word))
                try await writer.shows(text)
                text += " "
            }
        }
        #expect(words.count > 20)
        #expect(wrong.allSatisfy { $0 < 6 }, "\(wrong.map { words[$0] })")
    }
}
