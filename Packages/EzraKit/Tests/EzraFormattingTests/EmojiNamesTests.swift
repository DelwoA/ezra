import Foundation
import Testing

@testable import EzraFormatting

private let everything = EmojiList { _ in true }

/// The list that ships with the keyboard, for English.
private let shipped: Data = {
    let folder = URL(filePath: #filePath).appending(path: "../../../../../Keyboard/EzraKeyboard/Words")
    let name = EmojiNames.fileName(for: "en")
    return (try? Data(contentsOf: folder.appending(path: "\(name).txt").standardized)) ?? Data()
}()

private func memory(after used: [String]) -> EmojiMemory {
    var memory = EmojiMemory()
    for emoji in everything.emoji(for: used) { memory.use(emoji.text, of: emoji) }
    return memory
}

/// The emoji at the right of the words.
private func offered(
    _ before: String, _ after: String = "", isDictated: Bool = false, names: Data = shipped,
    memory: EmojiMemory = EmojiMemory(), learned: Memory? = nil,
    canDraw: (String) -> Bool = { _ in true }
) -> [SuggestedEmoji] {
    let cursor = CursorContext(before: before, after: after, field: nil)
    guard let context = WordContext(cursor, isFinished: isDictated) else { return [] }
    return EmojiNames(names).suggestions(
        for: context, memory: { memory }, learned: learned, canDraw: canDraw)
}

private func texts(_ before: String, _ after: String = "") -> [String] {
    offered(before, after).map(\.text)
}

/// What the field holds after a tap on the first emoji for `seen`, with "|" for the cursor. Nil if nothing is offered,
/// or if the tap does nothing.
private func tapped(
    _ seen: String, _ after: String = "", butNow now: String? = nil, isDictated: Bool = false
) -> String? {
    let before = now ?? seen
    let cursor = CursorContext(before: before, after: after, field: nil)
    return offered(seen, after, isDictated: isDictated).first?.edit(at: cursor).map {
        before.dropLast($0.deletions) + $0.insertion + after.prefix($0.steps) + "|"
            + after.dropFirst($0.steps)
    }
}

@Suite struct EmojiNamesTests {
    /// Catches an emoji that nobody means by that word, and an entry that a later run of the script loses.
    @Test(arguments: [
        "check": ["✅", "☑️"], "tick": ["✅", "☑️"], "done": ["✅"], "love": ["❤️", "😍"], "loves": ["❤️", "😍"],
        "heart": ["❤️"], "hearts": ["❤️"], "fire": ["🔥"], "birthday": ["🎂", "🎉"], "thumbs up": ["👍"],
        "coffee": ["☕"], "pizza": ["🍕"], "four leaf clover": ["🍀"], "valentine's day": ["💝", "❤️"],
    ])
    func whatPeopleMean(typed: String, emoji: [String]) {
        #expect(texts(typed) == emoji)
        #expect(texts("so " + typed + " ") == emoji)
    }

    /// Catches a rule that also takes small words, words with other meanings, and the letters of another word: the "his"
    /// that would be more than one "hi", and "we'll" without its apostrophe.
    @Test(
        arguments: [
            "a", "i", "on", "in", "up", "new", "back", "free", "top", "id", "end", "soon", "cool", "right",
            "left", "down", "one", "ten", "monday", "blue", "man", "mate", "cancer", "rose", "his", "times",
            "we'll", "she'll", "chec", "checke", "thumbs", "ape", "mage", "mama", "un",
            "bangs", "colds", "slows", "waters",
        ])
    func mostWordsHaveNone(typed: String) {
        #expect(texts("so " + typed) == [])
        #expect(texts("so " + typed + " ") == [])
    }

    /// Catches a list that wants the small letters of the file, or no accent.
    @Test(arguments: ["Check", "CHECK", "chéck"])
    func capitalsAndAccentsMakeNoDifference(typed: String) {
        #expect(texts(typed) == ["✅", "☑️"])
    }

    /// Catches a flag beside every turkey, and a country that nobody finds.
    @Test func aCountryNeedsItsCapital() {
        #expect(texts("a turkey") == ["🦃"])
        #expect(texts("in Turkey") == ["🇹🇷", "🦃"])
        #expect(texts("in Sri Lanka ") == ["🇱🇰"])
        #expect(texts("in china") == [])
        #expect(texts("in Côte d’Ivoire") == ["🇨🇮"])
    }

    /// Catches an emoji that is gone after "congrats!", and one beside a word that is only a part of something.
    @Test func whereAWordStands() {
        for text in ["check.", "check! ", "check?!", "(check", "\"check", "yes, check", "line\ncheck"] {
            #expect(texts(text) == ["✅", "☑️"], "\(text)")
        }
        for text in [
            "@fire", "#love", "well-check", "docs/check", "5check", "check,", "check, ", "check  ", "check\n",
            "check 5", "", " ",
        ] {
            #expect(texts(text) == [], "\(text)")
        }
        // The end of a long word that is cut off could be a word.
        #expect(texts(String(repeating: "x", count: 200) + "check") == [])
        #expect(texts(String(repeating: "x ", count: 200) + "check") == ["✅", "☑️"])
    }

    /// Catches an offer that would change the text after the cursor, or replace a selection.
    @Test func nothingInsideAWordOrWithASelection() {
        #expect(texts("check", "mark") == [])
        #expect(texts("check", " it") == ["✅", "☑️"])
        let selected = CursorContext(before: "check", after: "", hasSelection: true, field: nil)
        #expect(offered("check")[0].edit(at: selected) == nil)
        #expect(offered("check")[0].edit(at: .init(before: "check", after: "mark", field: nil)) == nil)
    }

    /// Catches the longest name that loses against its last word, and a name over two lines.
    @Test func theLongestNameWins() {
        #expect(texts("a heart") == ["❤️"])
        #expect(texts("a broken heart") == ["💔"])
        #expect(texts("a broken\nheart") == ["❤️"])
    }

    /// Catches the usual order for somebody who always takes the other one, and a yellow hand for somebody who has
    /// chosen a tone.
    @Test func theUsersOwnComesFirstAndHasItsTone() throws {
        #expect(offered("check", memory: memory(after: ["☑️"])).map(\.text) == ["☑️", "✅"])
        #expect(offered("check", memory: memory(after: ["☑️", "✅", "✅"])).map(\.text) == ["✅", "☑️"])
        #expect(offered("check", memory: memory(after: ["🐶"])).map(\.text) == ["✅", "☑️"])
        let thumb = try #require(offered("thumbs up").first?.emoji)
        var chosen = EmojiMemory()
        chosen.use("👍🏽", of: thumb)
        #expect(offered("thumbs up", memory: chosen).map(\.text) == ["👍🏽"])
    }

    /// Catches an emoji that counts twice, not at all, or in its tone, which the panel would then not find.
    @Test func aTapCountsOnce() throws {
        let toned = try #require(offered("thumbs up").first)
        var used = memory(after: ["🐶", "🐶"])
        used.use(toned.text, of: toned.emoji)
        #expect(used.frequent(in: everything).prefix(2).map(\.text) == ["🐶", "👍"])
        used.use(toned.text, of: toned.emoji)
        used.use(toned.text, of: toned.emoji)
        #expect(used.frequent(in: everything).prefix(2).map(\.text) == ["👍", "🐶"])
    }

    /// Catches an empty box on an older iOS, and a tone that it cannot draw.
    @Test func whatIOSCannotDrawIsNotOffered() {
        let made = Data("# A remark\nx 🫪? 👍+\ny 🫪?\nz 🫹+?".utf8)
        #expect(offered("x", names: made).map(\.text) == ["🫪", "👍"])
        #expect(offered("x", names: made, canDraw: { _ in false }).map(\.text) == ["👍"])
        #expect(offered("y", names: made, canDraw: { _ in false }) == [])
        #expect(offered("z", names: made, canDraw: { $0 == "🫹" }).map(\.emoji.takesTone) == [false])
        #expect(offered("x", names: Data()) == [])
    }

    /// Catches an emoji that is written in another way than in the panel, so that its use and its tone are not found, a
    /// name that nobody can type, and one that stands there twice or in the wrong place, where no search finds it.
    @Test func theFileIsSound() {
        let lines = String(decoding: shipped, as: UTF8.self).split(separator: "\n")
            .filter { !$0.hasPrefix("# ") }.map { $0.split(separator: " ") }
        #expect(lines.count > 2_000)
        let panel = Set(everything.groups.flatMap(\.emoji))
        for line in lines {
            #expect((2...3).contains(line.count), "\(line)")
            let emoji = line.dropFirst().compactMap { Emoji(token: $0.utf8) { _ in true } }
            #expect(emoji.allSatisfy(panel.contains), "\(line)")
            #expect(Set(emoji).count == line.count - 1, "\(line)")
            let name = line[0].drop { $0 == "^" }
            #expect(EmojiNames.key(String(name).replacing("_", with: " ")) == name)
            #expect(name.split(separator: "_").count <= 3)
        }
        let names = lines.map { Array($0[0].utf8) }
        #expect(zip(names, names.dropFirst()).allSatisfy { $0.lexicographicallyPrecedes($1) })
    }
}

@Suite struct EmojiEditTests {
    /// Catches a word that stays beside its emoji, a finished one that goes, and a missing or a second space.
    @Test func aTapReplacesTheWordOrFollowsAFinishedOne() {
        #expect(tapped("check") == "✅ |")
        #expect(tapped("so CHECK") == "so ✅ |")
        #expect(tapped("check ") == "check ✅ |")
        #expect(tapped("check.") == "check. ✅ |")
        #expect(tapped("check! ") == "check! ✅ |")
        #expect(tapped("(check") == "(✅ |")
    }

    /// Catches "up" that goes alone, and "see" that goes too.
    @Test func aNameGoesAsAWhole() {
        #expect(tapped("see thumbs up") == "see 👍 |")
        #expect(tapped("see Thumbs Up ") == "see Thumbs Up 👍 |")
        #expect(tapped("a four leaf clover") == "a 🍀 |")
    }

    /// Catches a small word that goes too, although the emoji does not stand for it.
    @Test(arguments: [
        ("I'm in love", "I'm in ❤️ |"), ("the house is on fire", "the house is on 🔥 |"),
        ("I'm all done", "I'm all ✅ |"),
    ])
    func onlyTheWordOfTheEmojiGoes(typed: String, after: String) {
        #expect(tapped(typed) == after)
    }

    /// Catches a change to the text after the cursor, and two spaces.
    @Test func theTextAfterTheCursorStays() {
        #expect(tapped("check", " it") == "✅ |it")
        #expect(tapped("check ", "it") == "check ✅ |it")
        #expect(tapped("check", ".") == "✅|.")
        #expect(tapped("check", "\nBye") == "✅ |\nBye")
    }

    /// Catches half a word that stays, or another word that goes, because the text has changed since the emoji was found.
    @Test func aTapThatIsLateDoesNothingWrong() {
        #expect(tapped("check", butNow: "check ") == "check ✅ |")
        #expect(tapped("check ", butNow: "check") == "✅ |")
        for text in ["checke", "chec", "check o", "✅ ", "check, ", "", "elsewhere"] {
            #expect(tapped("check", butNow: text) == nil, "\(text)")
        }
        #expect(tapped("thumbs up", butNow: "thumbs u") == nil)
    }

    /// Catches a dictated word that disappears. Only typed words are replaced.
    @Test func aDictationStaysAsItIs() {
        #expect(tapped("I love coffee", isDictated: true) == "I love coffee ☕ |")
    }

    /// Catches a deletion that counts the letters which iOS still shows, and not those that were typed: "hearts" would
    /// leave an "h". Also a second quick tap, which would delete the emoji and what is in front of it.
    @Test func theTextOfTheLastKeyCounts() {
        var shift = ShiftState()
        shift.textChanged(from: "so heart", inserting: "s", capitals: .sentences, at: 10)
        #expect(shift.known("so heart", at: 10.1) == "so hearts")
        #expect(shift.known("elsewhere", at: 11) == "elsewhere", "the cursor may have moved since")
        shift.textChanged(from: "so check", deleting: 5, inserting: "✅ ", capitals: .sentences, at: 20)
        let now = shift.known("so check", at: 20.1)
        #expect(tapped("so check", butNow: now) == nil)
        #expect(ShiftState().known("so", at: 0) == "so")
    }

    /// Catches "✅ ." and a gap between two emoji, and a word that is glued to the emoji after it.
    @Test(arguments: ["❤️", "👨‍👩‍👧", "🇱🇰", "👍🏽", "✌🏽", "✅"])
    func theAutomaticSpaceMakesWay(emoji: String) {
        func meeting(_ key: Key, after text: String) -> AutomaticSpace.Meeting {
            let edit = SuggestedWord.Edit(deletions: 5, insertion: text, before: "")
            var space = AutomaticSpace(after: edit, before: "so check")
            return space.meets(key, before: "so \(text) ")
        }
        #expect(meeting(.character("."), after: emoji) == .hasToGo)
        #expect(meeting(.character("🎉"), after: emoji) == .hasToGo)
        #expect(meeting(.character(emoji), after: "🎉") == .hasToGo)
        #expect(meeting(.space, after: emoji) == .isAlreadyThere)
        for key in ["a", "1", "#"] { #expect(meeting(.character(key), after: emoji) == .nothing) }
        #expect(meeting(.character(emoji), after: "birthday") == .nothing)
        // One character for one delete.
        #expect(emoji.count == 1)
    }
}

@Suite struct EmojiPlaceTests {
    private struct Checker: SpellingChecker {
        func isWord(_ word: String) -> Bool? { false }
        func completions(of word: String) -> [String] { [] }
        func guesses(for word: String) -> [String] { [] }
    }

    private func places(_ text: String, hasOffer: Bool = false, isQuiet: Bool = false) async throws
        -> (usual: [String?], withEmoji: [String?])
    {
        let context = try #require(WordContext(CursorContext(before: text, after: "", field: nil)))
        var words = await WordSuggester(vocabulary: vocabulary)
            .suggestions(for: context, isQuiet: isQuiet, asking: Checker())
        let usual = words.places(hasOffer: hasOffer).map { $0?.text }
        words.emoji = EmojiNames(shipped).suggestions(
            for: context, memory: { EmojiMemory() }, canDraw: { _ in true })
        return (usual, words.places(hasOffer: hasOffer).map { $0?.text })
    }

    /// Catches a best word that moves or goes because of an emoji: beside Undo, and while the bar is quiet.
    @Test(arguments: [false, true], [false, true])
    func onlyTheRightPlaceChanges(hasOffer: Bool, isQuiet: Bool) async throws {
        for text in ["so check", "so check "] {
            let (usual, withEmoji) = try await places(text, hasOffer: hasOffer, isQuiet: isQuiet)
            #expect(withEmoji == [usual[0], usual[1], nil], "\(text)")
        }
        #expect(try await places("so check").usual[1] != nil, "otherwise this shows nothing")
        #expect(try await places("so check").usual[2] != nil)
    }

    /// Catches an emoji that is gone in every field where the keys type curly quotes.
    @Test func theEmojiStaysBesideCurlyApostrophes() {
        let emoji = offered("check")
        #expect(emoji.count == 2)
        #expect(Suggestions(words: [], emoji: emoji).withCurlyApostrophes.emoji == emoji)
    }

    /// Catches a correction that makes room for an emoji.
    @Test func aSlipKeepsItsCorrection() async throws {
        let (usual, withEmoji) = try await places("so teh")
        #expect(usual[1] == "the")
        #expect(withEmoji == usual)
    }

    /// Catches two emoji that are too narrow for a finger, and three.
    @Test func howManyFit() {
        #expect([0, 60, 87.9, 88, 133, 400].map(SuggestedEmoji.count) == [1, 1, 1, 2, 2, 2])
    }
}

/// What the user takes for a word, and what he has added.
@Suite struct LearnedEmojiTests {
    /// Catches an emoji that the user never takes and that stays the first one, and a favourite that wins over the one he
    /// takes for this very word.
    @Test func whatHeTakesForAWordComesFirst() throws {
        var learned = try Memory()
        let often = memory(after: ["✅"])
        #expect(offered("check", memory: often, learned: learned).map(\.text) == ["✅", "☑️"])
        learned.typed.apply(.emoji("☑️ check"))
        #expect(offered("Check ", memory: often, learned: learned).map(\.text) == ["☑️", "✅"])
        #expect(offered("tick", memory: often, learned: learned).map(\.text) == ["✅", "☑️"])
    }

    /// Catches an added emoji that does not come, that comes twice or without its tone, and a forgotten one that stays.
    @Test func whatHeAddsAndForgets() throws {
        var learned = try Memory()
        try learned.yours.add("kottu", emoji: "🍛")
        try learned.yours.add("check", emoji: "☑️")
        try learned.yours.add("done", emoji: "👍🏽")
        #expect(offered("one kottu", learned: learned).map(\.text) == ["🍛"])
        #expect(offered("check", learned: learned).map(\.text) == ["☑️", "✅"])
        #expect(offered("done", learned: learned).map(\.text) == ["👍🏽", "✅"])
        #expect(offered("kottu", learned: learned) { _ in false } == [], "from a newer iOS")
        let item = try #require(learned.items(with: vocabulary).first { $0.emoji == "👍🏽" })
        learned.yours.forget(item)
        #expect(offered("done", learned: learned).map(\.text) == ["✅"])
        // One that everybody has.
        learned.typed.apply(.emoji("✅ done"))
        learned.yours.forget(try #require(learned.items(with: vocabulary).first { $0.emoji == "✅" }))
        #expect(offered("done", learned: learned) == [])
        #expect(offered("check", learned: learned).map(\.text) == ["☑️", "✅"], "for this word only")
    }
}
