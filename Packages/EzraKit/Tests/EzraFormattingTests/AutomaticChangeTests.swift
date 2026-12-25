import Foundation
import Testing

@testable import EzraFormatting

/// Types into a text as the keyboard does.
private struct Typist {
    var writer = Writer()
    var automatic = AutomaticChange()
    var doubleSpace = DoubleSpace()
    var capitals = Capitals.sentences
    var punctuation = SmartPunctuation(hasQuotes: false, hasDashes: false)
    var text = ""
    /// What stands behind the cursor.
    var after = ""
    let field = UUID()
    /// iOS reports the text from before each key once more.
    var isLate = false
    private var shift = ShiftState()
    private var time = 0.0

    init(_ entries: [(typed: String, text: String)] = replacements) {
        writer.suggester.personal = PersonalWords(entries)
    }

    static let replacements = [
        (typed: "omw", text: "On my way!"), (typed: "brb", text: "be right back"),
        (typed: "@@", text: "me@example.org"), (typed: "mail", text: "me@example.org"),
        (typed: "will", text: "Will"),
        (typed: "zaphiro", text: "Zaphiro"), (typed: "TBD", text: "to be decided"), (typed: "u", text: "you"),
    ]

    var cursor: CursorContext { CursorContext(before: text, after: after, field: field) }

    /// Types characters one by one. "⌫" is delete.
    ///
    /// - Parameter isQuick: two spaces make a full stop.
    mutating func types(_ keys: String, isQuick: Bool = false) async throws {
        for key in keys {
            time += isQuick ? 0.1 : 1
            // The words follow each key, long before the next one.
            if WordContext(cursor) != nil, after.isEmpty { try await writer.shows(text) }
            if shift.showsNothing { automatic.forget() }
            let before = text
            if key == "⌫" {
                delete()
            } else if key == " ", doubleSpace.tap(at: time, before: text) {
                write(". ", deleting: 1)
            } else {
                write(String(key))
            }
            if key != " " { doubleSpace.reset() }
            shift.textChanged(
                from: before, deleting: before.count, inserting: text, capitals: capitals, at: time)
            if isLate { report(before) }
        }
    }

    private mutating func report(_ before: String) {
        _ = shift.follow(
            CursorContext(before: before, after: after, field: field), hasText: { !text.isEmpty },
            capitals: capitals, at: time)
    }

    /// The app sends the message with a button of its own.
    mutating func sends() {
        time += 1
        text = ""
        report("")
    }

    private mutating func write(_ key: String, deleting deleted: Int = 0) {
        let (mark, hyphens) = punctuation.typed(key, before: text)
        if hyphens > 0 { automatic.deleted() }
        let deleted = deleted + hyphens
        let change = automatic.change(endedBy: mark, before: text, capitals: capitals) {
            writer.suggester.automaticText(for: $0, in: writer.language)
        }
        automatic.typed(mark, before: text)
        text.removeLast(deleted)
        guard let change, AutomaticChange.isPossible(at: cursor) else {
            text += mark
            return
        }
        automatic.record(change, at: cursor)
        text.removeLast(change.deletions)
        text += change.text + mark
    }

    private mutating func delete() {
        if let old = automatic.takeBack(at: cursor) {
            text.removeLast(old.deletions)
            text += old.typed
        } else {
            automatic.deleted()
            text = String(text.dropLast())
        }
    }

    /// A dictation or a copy.
    mutating func inserts(_ new: String) {
        automatic.forget()
        text += new
    }
}

/// What stands in the field after these keys.
private func typed(
    _ keys: String, after start: String = "", behind: String = "", capitals: Capitals = .sentences,
    isQuick: Bool = false, isSmart: Bool = false
) async throws -> String {
    var typist = Typist()
    typist.punctuation = SmartPunctuation(hasQuotes: isSmart, hasDashes: isSmart)
    typist.capitals = capitals
    typist.text = start
    typist.after = behind
    try await typist.types(keys, isQuick: isQuick)
    return typist.text
}

struct TextReplacementTests {
    /// Catches an abbreviation that stays, one that loses the mark behind it, and one that needs a space.
    @Test(arguments: [
        ("so omw ", "so On my way! "), ("so omw\n", "so On my way!\n"), ("so omw,", "so On my way!,"),
        ("so brb.", "so be right back."), ("(omw)", "(On my way!)"), ("“omw”", "“On my way!”"),
        ("ok\nbrb ", "ok\nbe right back "), ("to @@ ", "to me@example.org "), ("see u ", "see you "),
        ("so omw brb ", "so On my way! be right back "),
    ])
    func aFinishedAbbreviationIsWrittenOut(keys: String, text: String) async throws {
        #expect(try await typed(keys) == text)
    }

    /// Catches a change in the middle of a word, in an address, by an apostrophe, and a friend called Will who changes
    /// the word "will".
    @Test(arguments: [
        "so omw", "so omww ", "so xomw ", "me@omw ", "#omw ", "/omw ", "well-omw ", "3omw ", "omw's ",
        "x.omw ",
        "I will ", "so zaphiro ", "so omw-",
    ])
    func everythingElseStays(keys: String) async throws { #expect(try await typed(keys) == keys) }

    /// Catches an abbreviation that is not recognised where shift came by itself, and one in capitals that is changed.
    @Test func capitals() async throws {
        #expect(try await typed("Omw ") == "On my way! ")
        #expect(try await typed("Brb ") == "Be right back ")
        #expect(try await typed("brb ") == "be right back ", "the user has turned shift off")
        #expect(try await typed("Ok. Brb ") == "Ok. Be right back ")
        #expect(try await typed("Mail ") == "me@example.org ", "an address has no capital")
        #expect(try await typed("so Omw ") == "so Omw ", "this capital is the user's")
        #expect(try await typed("so Brb ", capitals: .words) == "so Be right back ")
        for keys in ["OMW ", "so OMW ", "OMw "] { #expect(try await typed(keys) == keys) }
        #expect(try await typed("OMW ", capitals: .all) == "OMW ")
        #expect(try await typed("so TBD ") == "so to be decided ", "it is written that way")
    }

    /// Catches a dictated or pasted abbreviation that changes, also if a part of it was typed.
    @Test func onlyWhatTheKeysTypedChanges() async throws {
        for (inserted, keys) in [("so omw", " "), ("so om", "w ")] {
            var typist = Typist()
            typist.inserts(inserted)
            try await typist.types(keys)
            #expect(typist.text == "so omw ")
        }
        var typist = Typist()
        try await typist.types("so om")
        typist.inserts("w")
        try await typist.types(" ")
        #expect(typist.text == "so omw ")
    }

    /// Catches a pasted "i" that changes because the user typed another word that ends in one and then moved the cursor.
    @Test func afterATapElsewhereNothingChanges() async throws {
        var typist = Typist()
        try await typist.types("so hi")
        typist.text = "part i"
        try await typist.types(" ")
        #expect(typist.text == "part i ")
    }

    /// Catches half a text that stays behind: a delete may remove less than one of these characters.
    @Test(arguments: [("ආයුබෝවන්", false), ("नमस्ते", false), ("👨‍👩‍👧👍🏽 ok", true), ("Grüße", true)])
    func aTextIsTakenBackOnlyIfItsCharactersGoAsAWhole(text: String, isTakenBack: Bool) async throws {
        var typist = Typist([(typed: "hii", text: text)])
        try await typist.types("so hii ")
        #expect(typist.text == "so \(text) ")
        try await typist.types("⌫")
        #expect(typist.text == (isTakenBack ? "so hii" : "so \(text)"))
    }

    /// Catches a change that would tear a word apart, and one with a selection.
    @Test func nothingChangesInsideAWord() async throws {
        #expect(try await typed("omw ", after: "so ", behind: "ard") == "so omw ")
        #expect(try await typed("omw ", after: "so ", behind: " then") == "so On my way! ")
        #expect(
            !AutomaticChange.isPossible(
                at: CursorContext(before: "omw", after: "", hasSelection: true, field: nil)))
    }

    /// Catches a delete that only removes the space, one that removes too much, and an abbreviation that is written out
    /// again although the user has just said no.
    @Test func oneDeleteTakesItBack() async throws {
        #expect(try await typed("so omw ⌫") == "so omw")
        #expect(try await typed("so omw,⌫") == "so omw")
        #expect(try await typed("so omw\n⌫") == "so omw")
        #expect(try await typed("so omw ⌫⌫") == "so om", "the second one deletes as always")
        for rest in [" ", "⌫w ", "⌫⌫⌫omw ", " ⌫ ", ", "] {
            let text = try await typed("so omw ⌫\(rest)")
            #expect(text.hasPrefix("so omw") && !text.contains("On my way"), "\(rest)")
        }
    }

    /// Catches a refusal that counts everywhere from then on.
    @Test func elsewhereItStillWorks() async throws {
        #expect(try await typed("so omw ⌫ and omw ") == "so omw and On my way! ")
        var typist = Typist()
        try await typist.types("omw ⌫")
        #expect(typist.text == "omw")
        // The next message also starts with it.
        typist.sends()
        try await typist.types("omw ")
        #expect(typist.text == "On my way! ")
    }

    /// Catches a word that was sent without a space and hangs on to the first one of the next message, and a first
    /// letter that is forgotten because iOS still shows the empty field.
    @Test(arguments: [false, true])
    func theNextMessageStartsAnew(isLate: Bool) async throws {
        var typist = Typist()
        typist.isLate = isLate
        try await typist.types("omw ")
        #expect(typist.text == "On my way! ")
        try await typist.types("thanks")
        typist.sends()
        try await typist.types("omw ")
        #expect(typist.text == "On my way! ")
        try await typist.types("⌫")
        #expect(typist.text == "omw")
    }

    /// Catches a delete that brings the abbreviation back long after, or in another text.
    @Test func onlyTheNextKeyTakesItBack() async throws {
        #expect(try await typed("so omw a⌫") == "so On my way! ")
        #expect(try await typed("so omw a⌫⌫") == "so On my way!")
        var typist = Typist()
        try await typist.types("so omw ")
        typist.text = "Another text "
        try await typist.types("⌫")
        #expect(typist.text == "Another text")
        try await typist.types(" omw ")
        // The cursor was moved.
        typist.automatic.forget()
        try await typist.types("⌫")
        #expect(typist.text == "Another text On my way!")
    }

    /// Catches a full stop that is lost behind the longer text.
    @Test func twoQuickSpacesStillMakeAFullStop() async throws {
        #expect(try await typed("so brb  ", isQuick: true) == "so be right back. ")
        #expect(try await typed("so brb  ") == "so be right back  ")
    }

    /// Catches a letter that is deleted although iOS has not shown it yet.
    @Test func aLateFieldChangesNothing() {
        var automatic = AutomaticChange()
        for letter in ["o", "m", "w"] { automatic.typed(letter, before: "so ") }
        // Only the end of what was typed can be seen yet, and it looks like a word of its own.
        for word in ["uu", "ii"] {
            var twice = AutomaticChange()
            for letter in word { twice.typed(String(letter), before: "part ") }
            let before = "part \(word.dropLast())"
            #expect(twice.change(endedBy: " ", before: before, capitals: .sentences) { _ in "x" } == nil)
        }
        for before in ["so om", "so ", "", nil] {
            #expect(automatic.change(endedBy: " ", before: before, capitals: .sentences) { _ in "x" } == nil)
        }
        #expect(
            automatic.change(endedBy: " ", before: "so omw", capitals: .sentences) { _ in "x" }?.deletions
                == 3)
    }

    /// Catches replacements that are lost behind a large address book.
    @Test func aLargeAddressBookDoesNotHideThem() async throws {
        let names = (0..<PersonalWords.most).map { (typed: "name\($0)", text: "Name\($0)") }
        var typist = Typist(names + Typist.replacements)
        try await typist.types("so omw ")
        #expect(typist.text == "so On my way! ")
    }

    /// Catches a bar that shows one thing while the space writes another, also in another language.
    @Test func theBarShowsWhatTheSpaceWillWrite() async throws {
        var typist = Typist()
        #expect(try await typist.writer.places("so omw")[1] == "On my way!")
        #expect(try await typist.writer.places("so u")[1] == "you")
        #expect(try await typist.writer.places("oya kohomada omw") == ["omw", "On my way!", ""])
        #expect(try await typist.writer.places("oya kohomada OMW")[1] == "OMW")
        #expect(try await typist.writer.places("oya kohomada Omw")[1] == "Omw", "this capital is the user's")
        #expect(try await typist.writer.places("oya kohomada. Omw")[1] == "On my way!")
        #expect(
            try await typist.writer.places("oya kohomada zaphiro")[1] == "zaphiro", "a name is only a guess")
        #expect(try await typed("oya kohomada omw ") == "oya kohomada On my way! ")
    }
}

/// The changes of a word, with keys that type curly quotes and dashes.
struct AutomaticChangeWithCurlyQuotesTests {
    /// Catches an "i'm" that stays small because of its apostrophe, an abbreviation in quotes or behind a dash that is not
    /// found, and one with an apostrophe of its own.
    @Test(arguments: [
        ("so i'm ", "so I’m "), ("so i'll.", "so I’ll."), ("so \"omw\"", "so “On my way!”"),
        ("so 'omw ", "so ‘On my way! "), ("so--omw ", "so\u{2014}On my way! "), ("so i--", "so i\u{2014}"),
        ("omw's ", "omw’s "), ("5--7 ", "5\u{2013}7 "),
    ])
    func wordsChangeAsEver(keys: String, text: String) async throws {
        #expect(try await typed(keys, isSmart: true) == text)
    }

    /// Catches a replacement that ends with a quote and cannot be taken back, and one that is typed with an apostrophe.
    @Test func quotesInTheReplacementItself() async throws {
        var typist = Typist([(typed: "nn", text: "say \"no\""), (typed: "C'mb", text: "Colombo")])
        typist.punctuation = SmartPunctuation(hasQuotes: true, hasDashes: true)
        try await typist.types("so nn\"")
        #expect(typist.text == "so say \"no\"”")
        try await typist.types("⌫")
        #expect(typist.text == "so nn")
        try await typist.types(" to C'mb ")
        #expect(typist.text == "so nn to Colombo ")
    }

    /// Catches a curly apostrophe that breaks the record of what was typed here: an "i’m" that one delete does not take
    /// back or that changes again, one that somebody else began, and a "don’t" that no longer counts as English.
    @Test func whatWasTypedHereHasCurlyApostrophesToo() async throws {
        var typist = Typist()
        typist.punctuation = SmartPunctuation(hasQuotes: true, hasDashes: true)
        typist.isLate = true
        try await typist.types("so i'm ")
        #expect(typist.text == "so I’m ")
        try await typist.types("⌫")
        #expect(typist.text == "so i’m")
        try await typist.types(" ")
        #expect(typist.text == "so i’m ")

        #expect(try await typed("m ", after: "so i’", isSmart: true) == "so i’m ")
        #expect(try await typed("so don't i ", isSmart: true) == "so don’t I ")
    }

    /// Catches a delete that takes a dash back to two hyphens, or that takes more than the one character.
    @Test func deleteTakesOneCharacter() async throws {
        #expect(try await typed("so --⌫", isSmart: true) == "so ")
        #expect(try await typed("so \"⌫", isSmart: true) == "so ")
        #expect(try await typed("so i'm ⌫", isSmart: true) == "so i’m")
        #expect(try await typed("so omw\"⌫", isSmart: true) == "so omw")
        #expect(try await typed("ok'  ", isQuick: true, isSmart: true) == "ok’. ")
    }
}

struct CapitalITests {
    @Test(arguments: [
        ("so i ", "so I "), ("so i\n", "so I\n"), ("so i, ", "so I, "), ("so i? ", "so I? "),
        ("so i'm ", "so I'm "),
        ("so i’ll ", "so I’ll "), ("so i've.", "so I've."), ("so i'd ", "so I'd "), ("so (i ", "so (I "),
        ("dont i ", "dont I "),
    ])
    func aSingleIBecomesACapital(keys: String, text: String) async throws {
        #expect(try await typed(keys) == text)
    }

    /// Catches a point of a list, an abbreviation, a part of a word or an address, and a word of another language.
    @Test(arguments: [
        "so i", "so i.", "so i.e. ", "so i) ", "so (i) ", "so [i] ", "so it ", "so wi-i ", "so @i ", "so 3i ",
        "x.i ", "so i's ",
        "so ill ", "so im ", "so i-", "oya kohomada i ", "kohomada i'm ", "så i ", "ok så i ", "är i'm ",
        "මම i ", "@anna i ", "@anna i @marko ", "3 i ", "kohomada.lk i ",
    ])
    func everythingElseStays(keys: String) async throws { #expect(try await typed(keys) == keys) }

    /// Catches a capital that comes back after the user has turned shift off, and one in a field that wants none.
    @Test func theUserAndTheFieldDecide() async throws {
        #expect(try await typed("i ") == "i ")
        #expect(try await typed("Ok. i ") == "Ok. i ")
        #expect(try await typed("so i ", capitals: .none) == "so i ")
    }

    @Test func oneDeleteTakesItBack() async throws {
        #expect(try await typed("so i ⌫") == "so i")
        #expect(try await typed("so i ⌫ ") == "so i ")
        #expect(try await typed("so i'm ⌫") == "so i'm")
        #expect(try await typed("so i ⌫ and i ") == "so i and I ")
    }

    /// Catches a change at the start of a Singlish message, before its first word could say so.
    @Test func afterStrangersTheFirstWordsStay() async throws {
        var typist = Typist()
        try await typist.writer.sends("oya kohomada karanne")
        try await typist.types("Ok i ")
        #expect(typist.text == "Ok i ")
        try await typist.types("am here now and i ")
        #expect(typist.text == "Ok i am here now and I ")
    }

    /// Catches a change behind a word that nobody has judged: the checker rests, or the finger was faster.
    @Test func behindAnUnknownWordItStays() async throws {
        let suggester = WordSuggester(vocabulary: vocabulary)
        func text(after front: String) -> String? {
            suggester.automaticText(
                for: .init(typed: "i", front: front, mark: " ", capitals: .sentences), in: OtherLanguage())
        }
        #expect(text(after: "kohomada ") == nil)
        #expect(text(after: "tomorrow ") == "I", "the list alone knows this one")
    }
}
