import Foundation
import Testing

@testable import EzraFormatting

private let everything = EmojiList { _ in true }

/// The words that ship with the keyboard, for English.
private let shipped: Data = {
    let folder = URL(filePath: #filePath).appending(path: "../../../../../Keyboard/EzraKeyboard/Words")
    let name = EmojiWords.fileName(for: "en")
    return (try? Data(contentsOf: folder.appending(path: "\(name).txt").standardized)) ?? Data()
}()

/// Without the remarks at the top.
private let shippedLines = String(decoding: shipped, as: UTF8.self).split(separator: "\n")
    .filter { !$0.hasPrefix("# ") }

private func find(
    _ typed: String, words: Data = shipped, in list: EmojiList = everything, after used: [String] = []
) -> [String]? {
    var memory = EmojiMemory()
    for emoji in list.emoji(for: used) { memory.use(emoji.text, of: emoji) }
    return EmojiWords(words).find(typed, in: list, memory: memory)?.map(\.text)
}

/// A few lines like those of the file.
private func made(_ lines: String...) -> Data { Data(("# A remark.\n" + lines.joined(separator: "\n")).utf8) }

@Suite struct EmojiWordsTests {
    /// Catches an order in which people do not see at once what they mean. Each has to be the first.
    @Test(
        arguments: [
            ("heart", "❤️"), ("red hea", "❤️"), ("love", "❤️"), ("laugh", "😂"), ("lol", "😂"), ("ok", "👌"),
            ("fire", "🔥"), ("party", "🎉"), ("cry", "😭"), ("sad", "😭"), ("thanks", "🙏"), ("please", "🙏"),
            ("sri lanka", "🇱🇰"), ("100", "💯"), ("yes", "👍"), ("no", "👎"), ("hi", "👋"), ("think", "🤔"),
            ("clap", "👏"), ("birthday", "🎂"), ("christmas", "🎄"), ("pizza", "🍕"), ("coffee", "☕"),
            ("beer", "🍺"), ("dog", "🐶"), ("cat", "🐱"), ("sun", "☀️"), ("rain", "🌧️"), ("car", "🚗"),
            ("house", "🏠"), ("phone", "📱"), ("money", "💰"), ("check", "✅"), ("rocket", "🚀"), ("poop", "💩"),
            ("strong", "💪"), ("sleep", "😴"), ("broken", "💔"), ("shrug", "🤷"), ("wink", "😉"), ("star", "⭐"),
            ("cricket", "🏏"), ("elephant", "🐘"), ("congrats", "🎉"), ("moon", "🌙"), ("kiss", "😘"),
            ("mum", "👩"), ("easter", "🐰"), ("new year", "🥳"), ("vesak", "🪷"), ("wrong", "❌"),
        ])
    func whatPeopleMeanIsFirst(typed: String, expected: String) {
        #expect(find(typed)?.first == expected, "\(find(typed)?.prefix(5) ?? [])")
    }

    /// Catches a country that nobody finds because of an accent, an apostrophe or its other name.
    @Test(
        arguments: [
            ("cote d'ivoire", "🇨🇮"), ("Côte d’Ivoire", "🇨🇮"), ("ivory", "🇨🇮"), ("turkiye", "🇹🇷"),
            ("usa", "🇺🇸"), ("us", "🇺🇸"), ("U.S.", "🇺🇸"), ("uae", "🇦🇪"), ("swiss", "🇨🇭"),
            ("uk", "🇬🇧"), ("england", "🏴󠁧󠁢󠁥󠁮󠁧󠁿"), ("sao tome", "🇸🇹"), ("czech", "🇨🇿"),
        ])
    func aFlagIsFoundByItsCountry(typed: String, flag: String) {
        #expect(find(typed)?.first == flag)
    }

    /// Catches an emoji without a line, one that is written in another way than in the panel, and one without a name.
    @Test func everyEmojiHasWords() {
        let entries = shippedLines.map { $0.split(separator: " ") }
        #expect(entries.map { String($0[0]) } == everything.groups.flatMap(\.emoji).map(\.text))
        for entry in entries { #expect((entry.firstIndex(of: "|") ?? 0) > 1, "\(entry)") }
    }

    /// Catches words in the file that nobody can type, because the script and the search clean them differently.
    @Test func theFileAndTheSearchCleanWordsAlike() {
        let words = shippedLines.flatMap { $0.split(separator: " ").dropFirst().filter { $0 != "|" } }
        for word in Set(words) { #expect(EmojiWords.words(of: String(word)) == [String(word)]) }
    }

    /// Catches a search that wants the exact words, their order, or the small letters of the file.
    @Test(arguments: ["red heart", "HEART red", "héart, réd!", "  red   hea ", "re he"])
    func lettersCountAndNothingElse(typed: String) {
        #expect(find(typed)?.contains("❤️") == true)
    }

    /// Catches a word that is found in the middle of another one, and one word that is enough where two were typed.
    @Test func eachWordHasToBeginOne() {
        #expect(find("izza") == [])
        #expect(find("red pizza") == [])
        #expect(find("xqzw") == [])
    }

    /// Catches a line that says "nothing found" before anything was typed.
    @Test(arguments: ["", "  ", "?!", "'"])
    func withoutAWordThereIsNoSearch(typed: String) {
        #expect(find(typed) == nil)
    }

    /// Catches each step of the order. None of these emoji is a well known one.
    @Test func theOrder() {
        let words = made(
            "🦀 hatter | x", "🦐 crab | hat", "🦑 hat | x", "🦞 crab | hatter", "🐡 hat | x", "🐠 blue | y")
        #expect(find("hat", words: words) == ["🦑", "🐡", "🦐", "🦀", "🦞"])
        // The last one used comes first, but not before a word that fits better.
        #expect(find("hat", words: words, after: ["🦞", "🐡"]) == ["🐡", "🦑", "🦐", "🦞", "🦀"])
        #expect(find("hat", words: words, after: ["🐡", "🦑"]) == ["🦑", "🐡", "🦐", "🦀", "🦞"])
    }

    /// Catches a love letter in front of the heart, a party popper in front of the cake, and a well known emoji in front
    /// of the one that was used last.
    @Test func wellKnownOnesComeBeforeOthers() {
        let words = made(
            "💌 love letter |", "😍 face | love", "❤️ red heart | love", "🎂 love cake |", "🐶 dog | lovely")
        #expect(find("love", words: words) == ["🎂", "❤️", "😍", "💌", "🐶"])
        #expect(find("love", words: words, after: ["💌"]) == ["💌", "🎂", "❤️", "😍", "🐶"])
    }

    /// Catches a well known emoji that is missing on the panel, or there twice.
    @Test func theWellKnownOnesExist() {
        let texts = EmojiWords.wellKnown.split(whereSeparator: \.isWhitespace).map(String.init)
        #expect(everything.emoji(for: texts).map(\.text) == texts)
        #expect(Set(texts).count == texts.count)
    }

    /// Catches an empty box among the results on an older iOS.
    @Test func whatIOSCannotDrawIsNotFound() {
        #expect(find("sark")?.isEmpty == false)
        #expect(find("sark", in: EmojiList { _ in false }) == [])
    }

    /// Catches a keyboard that crashes or shows nonsense when its file is missing or cut off.
    @Test func aBrokenFileFindsNothing() {
        #expect(find("heart", words: Data()) == [])
        #expect(find("heart", words: Data("❤️".utf8)) == [])
        #expect(find("heart", words: Data("❤️ red hea".utf8)) == [])
    }

    /// Catches vowels that get lost in Sinhala, which is the next language.
    @Test func sinhalaKeepsItsVowels() {
        #expect(EmojiWords.words(of: "හදවත කුඩා") == ["හදවත", "කුඩා"])
    }
}
