import Foundation
import Testing

@testable import EzraFormatting

/// Somebody who writes and dictates, with the files as they would be on the disk. All names are made up.
struct MemoryWriter {
    var typed: Data?
    var spoken: Data?
    var yours = YourWords()
    private var keys = MemoryLearner()
    private var dictation = DictationLearner()
    /// Goes on where it ended, so that no word of it comes twice near another.
    private var nextFiller = 0

    static let fillers = [
        "table", "river", "yellow", "window", "engine", "winter", "forest", "bottle", "market", "summer",
        "garden", "kitchen", "blanket", "planet", "island", "camera", "ticket", "museum", "bridge", "hammer",
        "pocket", "jacket", "mirror", "ladder", "castle", "candle", "pillow", "button", "carpet", "basket",
        "monkey", "rabbit", "turtle", "spider", "orange", "lemon", "carrot", "potato", "cheese", "butter",
    ]

    var memory: Memory { get throws { try Memory(typed: typed, spoken: spoken, yours: yours.data) } }

    /// Types a text on the keys, and the keyboard saves.
    mutating func type(_ text: String) throws {
        var counts = try MemoryCounts(typed)
        let thousand = counts.thousand
        for word in FinishedWord.words(in: text) {
            _ = keys.learn(word, in: &counts, yours: yours, vocabulary: vocabulary)
        }
        keys.endText()
        typed = counts.saved(after: thousand, yours: yours, vocabulary: vocabulary)
    }

    mutating func say(_ text: String) throws {
        spoken = dictation.learn(text, in: try memory, with: vocabulary) ?? spoken
    }

    /// Other words, each in a sentence of its own, so that the next use of a word counts.
    mutating func wait(_ words: Int = 30, dictating: Bool = false) throws {
        let text = (0..<words).map { Self.fillers[(nextFiller + $0) % Self.fillers.count] + "." }
            .joined(separator: " ")
        nextFiller += words
        if dictating { try say(text) } else { try type(text) }
    }

    /// Writes it so often that it counts each time.
    mutating func type(_ text: String, times: Int) throws {
        for _ in 0..<times {
            try type(text)
            try wait()
        }
    }

    mutating func say(_ text: String, times: Int) throws {
        for _ in 0..<times {
            try say(text)
            try wait(dictating: true)
        }
    }

    /// iOS ends the keyboard and the app, and starts them again.
    mutating func restart() {
        keys = MemoryLearner()
        dictation = DictationLearner()
    }

    /// The lines of a file that say this openly.
    func lines(with text: String, in data: Data?) -> [Substring] {
        String(decoding: data ?? Data(), as: UTF8.self).split(separator: "\n").filter {
            (" " + $0 + " ").contains(" \(text) ")
        }
    }

    func item(_ text: String) throws -> MemoryItem? {
        try memory.items(with: vocabulary).first { $0.text == text && $0.emoji == nil }
    }
}

/// What reaches the files. Each of these is a promise of the privacy page.
@Suite struct MemoryPrivacyTests {
    private var writer = MemoryWriter()

    /// Catches a password or the words of a wallet that can be read because a page asked for them twice.
    @Test mutating func aWordTypedTwiceToConfirmStaysHidden() throws {
        try writer.type("moonrakerz")
        try writer.type("moonrakerz")
        #expect(writer.lines(with: "moonrakerz", in: writer.typed).isEmpty)
        try writer.wait(27)
        try writer.type("moonrakerz")
        #expect(writer.lines(with: "moonrakerz", in: writer.typed).isEmpty, "29 words later")
        try writer.wait(1)
        try writer.type("moonrakerz")
        #expect(writer.lines(with: "moonrakerz", in: writer.typed).count == 1)
    }

    /// The same if iOS ends the keyboard between the two. The new one finds the code of the first in the file.
    @Test mutating func aNewProcessDoesNotTrustTheFirstUse() throws {
        try writer.type("moonrakerz")
        writer.restart()
        try writer.type("moonrakerz")
        #expect(writer.lines(with: "moonrakerz", in: writer.typed).isEmpty)
        try writer.wait()
        try writer.type("moonrakerz")
        #expect(writer.lines(with: "moonrakerz", in: writer.typed).count == 1)
    }

    /// If the file counts in thousands and a whole one lies between, no process has to remember anything.
    @Test mutating func aCodeOfAnEarlierThousandCountsAtOnce() throws {
        try writer.type("moonrakerz")
        try writer.wait(1_100)
        writer.restart()
        try writer.type("moonrakerz")
        #expect(writer.lines(with: "moonrakerz", in: writer.typed).count == 1)
    }

    /// Somebody says a password into a field that does not say that it is for one.
    @Test mutating func aDictationOfOneWordTeachesNothing() throws {
        for _ in 0..<3 {
            try writer.say("Moonrakerz.")
            #expect(writer.spoken.map { try? MemoryCounts($0).hasSeen("moonrakerz") } != true)
            try writer.wait(dictating: true)
        }
    }

    /// Catches two words of a passphrase that can be read because a page asked for them twice, although each of them could
    /// be read before.
    @Test mutating func twoWordsTypedTwiceToConfirmStayApart() throws {
        try writer.type("velvet. thunder.", times: 2)
        try writer.type("velvet thunder")
        try writer.type("velvet thunder")
        #expect(writer.lines(with: "velvet thunder", in: writer.typed).isEmpty)
        try writer.wait(25)
        try writer.type("velvet thunder")
        #expect(writer.lines(with: "velvet thunder", in: writer.typed).isEmpty, "29 words later")
        try writer.wait(1)
        try writer.type("velvet thunder")
        #expect(writer.lines(with: "velvet thunder", in: writer.typed).count == 1)
    }

    /// Codes can be tried with a dictionary, and two words that were used once say much more than one. Catches a file that
    /// has a trace of them.
    @Test mutating func twoWordsThatCameOnceTogetherLeaveNoTrace() throws {
        try writer.type("velvet. thunder.", times: 2)
        let before = writer.typed
        try writer.type("velvet thunder")
        let lines = String(decoding: try #require(writer.typed), as: UTF8.self).split(separator: "\n")
        let old = String(decoding: try #require(before), as: UTF8.self).split(separator: "\n")
        #expect(lines.count == old.count)
        #expect(!lines.contains { $0.hasPrefix("p ") || $0.hasPrefix("c ") })
        writer.restart()
        try writer.wait()
        try writer.type("velvet thunder")
        #expect(writer.lines(with: "velvet thunder", in: writer.typed).isEmpty, "the first use was forgotten")
        try writer.wait()
        try writer.type("velvet thunder")
        #expect(writer.lines(with: "velvet thunder", in: writer.typed).count == 1)
    }

    /// Catches a phrase that is written down although nobody could read its beginning before.
    @Test mutating func aPhraseGrowsFromWhatCanBeRead() throws {
        func readable() throws -> Set<String> {
            try Set(MemoryCounts(writer.typed).phrases.keys)
        }
        // First the words as codes, then the words and the pairs.
        try writer.type("velvet thunder over mountains", times: 2)
        #expect(writer.lines(with: "velvet thunder", in: writer.typed).count == 1)
        #expect(try MemoryCounts(writer.typed).phraseCodes.isEmpty)
        // A pair has to come three times before anything says how it goes on, and then it is one word more each time.
        try writer.type("velvet thunder over mountains", times: 1)
        #expect(try MemoryCounts(writer.typed).phraseCodes.count == 2)
        #expect(try readable().isEmpty)
        try writer.type("velvet thunder over mountains", times: 1)
        #expect(try readable() == ["velvet thunder over", "thunder over mountains"])
        try writer.type("velvet thunder over mountains", times: 1)
        #expect(try readable().contains("velvet thunder over mountains"))
    }

    /// Catches a house number, a code or an address in a phrase or a pair, and words that are joined across one.
    @Test(arguments: [
        "meet me at 12 harbour street", "code 4711 please", "mail anna@example.org now",
        "see example.org/list now", "flat b4 please", "the @harbour tag",
    ])
    mutating func nothingWithADigitOrAnAddressIsKept(text: String) throws {
        try writer.type(text, times: 8)
        for line in String(decoding: try #require(writer.typed), as: UTF8.self).split(separator: "\n") {
            guard ["w", "p", "g"].contains(line.prefix(1)) else { continue }
            let words = line.split(separator: " ").dropFirst().dropLast(2)
            #expect(words.allSatisfy { !$0.contains(where: \.isNumber) && !$0.contains("@") }, "\(line)")
            for part in ["example", "org", "at harbour", "code please", "flat please", "flat b", "anna"] {
                #expect(!(" " + words.joined(separator: " ") + " ").contains(" \(part) "), "\(line)")
            }
        }
    }

    /// Somebody spells a code or a name letter by letter.
    @Test mutating func lettersInARowAreNotJoined() throws {
        try writer.type("code is k d f j x", times: 8)
        let text = String(decoding: try #require(writer.typed), as: UTF8.self)
        #expect(writer.lines(with: "code is k", in: writer.typed).count == 1)
        #expect(!text.contains("k d") && !text.contains("d f"))
    }

    /// Catches pairs that run from one message or sentence into the next.
    @Test mutating func aSentenceEndsWhatBelongsTogether() throws {
        try writer.type("velvet. thunder", times: 4)
        try writer.type("velvet", times: 4)
        try writer.type("velvet, thunder", times: 4)
        try writer.type("velvet\nthunder", times: 4)
        #expect(!String(decoding: try #require(writer.typed), as: UTF8.self).contains("\np "))
    }

    /// Catches a file whose order tells which words were written together.
    @Test mutating func theOrderOfTheLinesSaysNothing() throws {
        try writer.type("velvet thunder copper saffron meadow anchor", times: 4)
        try writer.type("one more thing about anchors and other words which came once")
        let lines = String(decoding: try #require(writer.typed), as: UTF8.self).split(separator: "\n")
        for kind in ["w", "p", "g"] {
            let texts = lines.filter { $0.hasPrefix(kind + " ") }
                .map { $0.split(separator: " ").dropFirst().prefix { Int($0) == nil }.joined(separator: " ") }
            #expect(texts.count > 1 && texts == texts.sorted(), "\(kind)")
        }
        let marks = try #require(lines.first { $0.hasPrefix("f ") }).split(separator: " ").dropFirst(2)
            .compactMap { UInt32($0, radix: 16) }
        #expect(marks.count > 5 && marks == marks.sorted())
    }

    /// A word that is never offered, "sooo", and what is longer than any word.
    @Test mutating func someWordsAreNeverLearned() throws {
        let long = String(repeating: "abc", count: 9)
        try writer.type("shit sooo \(long) x", times: 4)
        for word in ["shit", "sooo", long, "x"] {
            #expect(writer.lines(with: word, in: writer.typed).isEmpty, "\(word)")
        }
    }
}

/// `typed.txt` and `spoken.txt` as files.
@Suite struct MemoryCountsTests {
    private var writer = MemoryWriter()

    /// Catches a line that is written in one way and read in another.
    @Test mutating func whatIsWrittenIsRead() throws {
        try writer.type("oya Nethmi ekka enawada machan", times: 6)
        var counts = try MemoryCounts(writer.typed)
        counts.apply(.emoji("✅ check"))
        counts.apply(.emoji("👍🏽 thumbs up"))
        counts.apply(.word("machan", written: "machan", isChosen: true))
        counts.apply(.wordOnce("koheda"))
        let data = counts.data()
        var again = try MemoryCounts(data)
        #expect(again.data() == data)
        #expect(again.words["nethmi"]?.capitals == "Nethmi")
        #expect(again.words["machan"]?.isChosen == true && again.words["oya"]?.isChosen == false)
        #expect(again.phrases["oya nethmi ekka"] != nil && again.pairs["enawada machan"] != nil)
        #expect(again.emoji.count == 2 && again.hasSeen("koheda"))
        #expect(again.finished == counts.finished && again.unknown == counts.unknown)
    }

    /// Catches one bad line that costs the user everything, or that ends up above the keys.
    @Test func damagedLinesAreSkipped() throws {
        let counts = try MemoryCounts(
            Data(
                """
                memory 1 a1b2 5000
                n many 1 2
                w good 4 2
                w half
                w bad four 2
                w n0t 4 2
                w other 4 2 Good
                w spaced  4 2 Spaced !
                p oya good 3
                p oya good 3 2
                p oya 3 2
                g oya good now 3 2
                g a b c d e f 3 2
                q later 3 2
                f 2 zz a1b2c3d4
                w \u{0}\u{1} 4 2
                """.utf8))
        #expect(counts.finished == 5000)
        #expect(Set(counts.words.keys) == ["good", "spaced"])
        #expect(counts.words["spaced"]?.capitals == "Spaced")
        #expect(Set(counts.pairs.keys) == ["oya good"])
        #expect(Set(counts.phrases.keys) == ["oya good now"])
        #expect(counts.wordCodes.count == 1 && counts.wordCodes[0xa1b2_c3d4] == 2)
        #expect(counts.offered == [0])
    }

    /// Catches a number that nobody can have written, and that stops the keyboard each time it adds something to it.
    @Test func damagedNumbersStopNothing() async throws {
        let most = "\(Int.max)"
        for finished in ["0", "5000", most] {
            let data = Data(
                """
                memory 1 a1b2 \(finished)
                n \(most) \(most)
                w kasun \(most) \(most)
                w oya \(most) 0
                p oya kasun \(most) \(most)
                g oya kasun kasun \(most) \(most)
                f \(most) a1b2c3d4
                """.utf8)
            var writer = MemoryWriter(typed: data, spoken: data)
            try writer.type("oya kasun", times: 2)
            try writer.say("oya kasun", times: 2)
            let memory = try writer.memory
            #expect(!memory.items(with: vocabulary).isEmpty)
            var suggester = WordSuggester(vocabulary: vocabulary)
            suggester.memory = memory
            for text in ["oya ", "oya k"] {
                let context = try #require(
                    WordContext(CursorContext(before: text, after: "", field: nil)))
                let words = await suggester.suggestions(for: context, asking: StrictChecker()).words
                #expect(!words.isEmpty)
            }
        }
    }

    /// Without the first line nobody knows the salt. A file of a later build is left alone.
    @Test func theFirstLineDecides() throws {
        for text in ["", "w good 4 2\n", "memory 1 salt 5\nw good 4 2", "memory 1 a1\nw good 4 2"] {
            #expect(try MemoryCounts(Data(text.utf8)).words.isEmpty, "\(text)")
        }
        #expect(throws: MemoryError.newerVersion) { try MemoryCounts(Data("memory 2 new\n".utf8)) }
        #expect(throws: MemoryError.newerVersion) { try Memory(spoken: Data("memory 2 new\n".utf8)) }
    }

    /// Letters of Sinhala take up to nine bytes. Catches a file that its own reader refuses, and then nothing is ever
    /// learned again.
    @Test func aFullFileIsNeverTooLarge() throws {
        var counts = MemoryCounts()
        let letters = (0..<24).map { "\(UnicodeScalar(0x0D9A + $0)!)\u{0DCA}\u{200D}\u{0DBB}\u{0DD3}" }
        func word(_ number: Int) -> String {
            (0..<8).map { letters[(number >> (3 * $0)) % 24] }.joined()
        }
        for number in 0..<3_300 {
            let words = (0..<5).map { word(number + $0) }
            #expect(number > 0 || words.allSatisfy(MemoryKey.isWord))
            counts.apply(.word(words[0], written: words[0], isChosen: false))
            counts.apply(.pair(words[..<2].joined(separator: " ")))
            counts.apply(.pair("\(words[0]) \(words[3])"))
            if number < 440 { counts.apply(.phrase(words.joined(separator: " "))) }
        }
        let data = counts.data()
        #expect(data.count <= MemoryCounts.longestFile)
        #expect(data.count > MemoryCounts.longestFile / 2, "it does not lose more than it has to")
        #expect(try MemoryCounts(data).words.count == counts.words.count)
    }

    // MARK: Tidying

    /// Catches a list that forgets what the user writes every day, or keeps what he wrote once long ago.
    @Test func theLeastUsefulGoes() throws {
        var counts = MemoryCounts()
        func write(_ word: String, times: Int) {
            for _ in 0..<times { counts.apply(.word(word, written: word, isChosen: false)) }
        }
        write("ages", times: 3)
        counts.apply(.pair("ages often"))
        counts.apply(.wordOnce("once"))
        for _ in 0..<90_000 { counts.apply(.finished(isUnknown: false, wasOffered: false)) }
        write("often", times: 2)
        counts.apply(.wordOnce("lately"))
        for number in 0..<MemoryCounts.mostWords { write("w\(number)", times: 1) }
        #expect(counts.words.count > MemoryCounts.mostWords)
        counts.tidy { _ in false }
        #expect(counts.words.count == MemoryCounts.mostWords)
        #expect(counts.words["often"] != nil && counts.words["ages"] == nil)
        #expect(counts.pairs.isEmpty, "a word that is gone cannot be read in a pair either")
        #expect(counts.hasSeen("lately") && !counts.hasSeen("once"))
    }

    /// Catches a slip that stays in the bar for ever, and a rare word that is lost because it looks like a common one.
    @Test func aRareSlipOfACommonWordGoes() {
        var counts = MemoryCounts()
        func write(_ word: String, times: Int, isChosen: Bool = false) {
            for _ in 0..<times { counts.apply(.word(word, written: word, isChosen: isChosen)) }
        }
        write("kohomada", times: 100)
        write("kohomda", times: 3)
        write("kihomada", times: 20)
        write("kohomads", times: 3, isChosen: true)
        write("kohomana", times: 3)
        write("mata", times: 100)
        write("mat", times: 2)
        // A name that is only close to it.
        for _ in 0..<3 { counts.apply(.word("matta", written: "Matta", isChosen: false)) }
        counts.tidy { $0 == "kohomana" }
        #expect(
            Set(counts.words.keys)
                == ["kohomada", "kihomada", "kohomads", "kohomana", "mata", "mat", "matta"])
    }

    /// The numbers for the chart. Catches a thousand that is still counting and looks like a bad one.
    @Test func theChartCountsFullThousands() throws {
        var counts = MemoryCounts()
        for number in 0..<2_500 {
            let isOffered = number.isMultiple(of: number < 1_000 ? 4 : 2)
            counts.apply(.finished(isUnknown: number < 700, wasOffered: isOffered))
        }
        let memory = try Memory(typed: counts.data())
        #expect(memory.typedWords == 2_500 && memory.unknownWords == 700)
        #expect(memory.offeredByThousand == [250, 500])
        for _ in 0..<30_000 { counts.apply(.finished(isUnknown: false, wasOffered: true)) }
        #expect(try Memory(typed: counts.data()).offeredByThousand == Array(repeating: 1_000, count: 20))
    }

    // MARK: Two keyboards

    /// Each repeats its changes on the file as it is by then. Catches the words of the other one being lost.
    @Test func changesAreRepeatedOnTheFileOfTheOther() throws {
        var first = MemoryCounts()
        let start = first.data()
        let changes: [MemoryCounts.Change] = [
            .finished(isUnknown: true, wasOffered: false), .word("oya", written: "oya", isChosen: false),
            .wordOnce("machan"), .phraseOnce("oya ekka enawada"),
        ]
        for change in changes { first.apply(change) }
        var second = try MemoryCounts(start)
        let others: [MemoryCounts.Change] = [
            .word("machan", written: "machan", isChosen: false), .phrase("oya ekka enawada"),
        ]
        for change in changes + others { second.apply(change) }
        for change in changes { second.apply(change) }
        #expect(second.finished == 2)
        #expect(second.words["oya"]?.use.uses == 3)
        #expect(second.words["machan"]?.use.uses == 3 && second.phrases["oya ekka enawada"]?.uses == 3)
        #expect(second.wordCodes.isEmpty && second.phraseCodes.isEmpty)
    }

    /// Catches a name that loses its capital because it began a sentence once, or a word that gets one there.
    @Test mutating func theUsualCapitalsWin() throws {
        try writer.type("oya Nethmi", times: 4)
        try writer.type("oya nethmi", times: 1)
        try writer.type("Machan oya", times: 5)
        let words = try MemoryCounts(writer.typed).words
        #expect(words["nethmi"]?.capitals == "Nethmi")
        #expect(words["machan"]?.capitals == nil)
    }
}

/// What the user does on the page, and what it means.
@Suite struct YourWordsTests {
    private var writer = MemoryWriter()

    /// Catches a correction that starts from nothing, in the word and in what it stands in, and a wrong spelling that comes
    /// back when it is heard again.
    @Test mutating func aCorrectedWordKeepsItsCounts() throws {
        try writer.say("call Carsun tomorrow", times: 5)
        let heard = try #require(try writer.item("Carsun"))
        #expect(heard.spoken == 5 && heard.typed == 0)
        try writer.yours.save(heard, as: "Kasun", isPinned: false)
        let item = try #require(try writer.item("Kasun"))
        #expect(item.spoken == 5 && item.isOffered && item.isShown && !item.isQuestion)
        #expect(item.was == ["carsun"])
        #expect(try writer.item("Carsun") == nil)
        #expect(try writer.item("call Kasun")?.spoken == 5)
        try writer.say("call Carsun tomorrow", times: 1)
        try writer.type("Kasun", times: 2)
        #expect(try writer.item("Kasun")?.spoken == 6)
        #expect(try writer.item("Kasun")?.typed == 2)
        // Once more, and back again.
        try writer.yours.save(try #require(try writer.item("Kasun")), as: "Kasoon", isPinned: true)
        #expect(try writer.item("Kasoon")?.spoken == 6)
        try writer.yours.save(try #require(try writer.item("Kasoon")), as: "carsun", isPinned: false)
        #expect(try writer.item("carsun")?.spoken == 6)
        #expect(writer.yours.entries.count == 1)
    }

    /// Catches a word that comes back because it is written again, on the keys or in a dictation, and one that is
    /// still there in a phrase or in the file.
    @Test mutating func aForgottenWordStaysForgotten() throws {
        try writer.type("oya machan ekka enawada", times: 5)
        try writer.say("oya machan ekka enawada", times: 5)
        #expect(try writer.item("oya machan ekka") != nil)
        writer.yours.forget(try #require(try writer.item("machan")))
        for _ in 0..<2 {
            #expect(try writer.memory.items(with: vocabulary).search("machan").isEmpty)
            try writer.type("oya machan ekka enawada", times: 3)
            try writer.say("oya machan ekka enawada", times: 3)
        }
        #expect(writer.lines(with: "machan", in: writer.typed).isEmpty)
        #expect(writer.lines(with: "machan", in: writer.spoken).isEmpty)
        #expect(try !String(decoding: writer.yours.data, as: UTF8.self).contains("machan"))
        #expect(try writer.item("ekka enawada") != nil, "the others stay")
        try writer.yours.add("machan")
        try writer.type("oya machan ekka enawada", times: 3)
        #expect(try writer.item("machan")?.typed ?? 0 >= 2)
    }

    /// The app's own file. Catches a word that stays there until the next dictation, a file that is written for nothing,
    /// and one that nobody can read and that would lose everything.
    @Test mutating func aForgottenWordLeavesTheDictatedWords() throws {
        try writer.type("oya machan ekka", times: 5)
        try writer.say("oya machan ekka", times: 5)
        #expect(try Memory.spokenWithoutForgotten(writer.spoken, yours: writer.yours.data) == nil)
        writer.yours.forget(try #require(try writer.item("machan")))
        let yours = try writer.yours.data
        let cleaned = try #require(try Memory.spokenWithoutForgotten(writer.spoken, yours: yours))
        let (old, new) = (try MemoryCounts(writer.spoken), try MemoryCounts(cleaned))
        #expect(!String(decoding: cleaned, as: UTF8.self).contains("machan"))
        #expect(new.words["ekka"] == old.words["ekka"] && new.finished == old.finished)
        #expect(try Memory.spokenWithoutForgotten(cleaned, yours: yours) == nil)
        #expect(try Memory.spokenWithoutForgotten(nil, yours: yours) == nil)
        #expect(throws: MemoryError.damaged) {
            try Memory.spokenWithoutForgotten(writer.spoken, yours: Data("{".utf8))
        }
        #expect(throws: MemoryError.newerVersion) {
            try Memory.spokenWithoutForgotten(Data("memory 2 new\n".utf8), yours: yours)
        }
    }

    /// Forgetting "oya machan" is not forgetting "machan".
    @Test mutating func aForgottenPairLeavesItsWords() throws {
        try writer.type("oya machan ekka", times: 6)
        writer.yours.forget(try #require(try writer.item("oya machan")))
        #expect(try writer.item("machan") != nil && writer.item("machan ekka") != nil)
        #expect(try writer.item("oya machan") == nil && writer.item("oya machan ekka") == nil)
    }

    /// Catches a word that vanishes together with its emoji.
    @Test mutating func aForgottenEmojiLeavesItsWord() throws {
        var counts = MemoryCounts()
        counts.apply(.emoji("🎉 machan"))
        counts.apply(.word("machan", written: "machan", isChosen: false))
        writer.typed = counts.data()
        let items = try writer.memory.items(with: vocabulary)
        let emoji = try #require(items.first { $0.kind == .emoji })
        #expect(emoji.text == "machan" && emoji.emoji == "🎉")
        writer.yours.forget(emoji)
        #expect(try writer.memory.items(with: vocabulary).map(\.kind) == [.word])
    }

    /// The page shows the item again with its new text, so it must find the entry again. Catches an entry for each save.
    @Test mutating func savingTwiceMakesOneEntry() throws {
        try writer.yours.add("let me know", isPinned: true)
        try writer.yours.save(
            try #require(try writer.item("let me know")), as: "Let me know", isPinned: false)
        let item = try #require(try writer.item("Let me know"))
        #expect(item.kind == .phrase && item.isAddedByUser && !item.isPinned)
        #expect(writer.yours.entries.count == 1 && writer.yours.entries[0].was == nil)
    }

    /// Undo saves the value from before.
    @Test mutating func theValueFromBeforeBringsEverythingBack() throws {
        try writer.type("oya machan", times: 3)
        let before = writer.yours
        writer.yours.forget(try #require(try writer.item("machan")))
        writer.yours = try YourWords(before.data)
        #expect(writer.yours == before)
        #expect(try writer.item("machan") != nil)
    }

    /// Catches a list that grows until the keyboard cannot read it, and one that loses words when it is full.
    @Test mutating func itHasLimits() throws {
        #expect(throws: YourWords.Problem.empty) { try writer.yours.add(" \n ") }
        #expect(throws: YourWords.Problem.tooLong) { try writer.yours.add(String(repeating: "a", count: 61)) }
        #expect(throws: YourWords.Problem.tooLong) {
            try writer.yours.add("one two three four five six seven")
        }
        try writer.yours.add("  kind \n regards,  ")
        #expect(writer.yours.entries.map(\.text) == ["kind regards,"])
        try writer.type("oya", times: 3)
        writer.yours.forget(try #require(try writer.item("oya")))
        for number in 1..<YourWords.mostEntries { try writer.yours.add("word\(number)") }
        #expect(writer.yours.hides("oya"), "the user's words do not push it out")
        // Forgetting works where nothing more can be added.
        try writer.type("machan", times: 3)
        writer.yours.forget(try #require(try writer.item("machan")))
        #expect(try writer.item("machan") == nil && YourWords(writer.yours.data).hides("machan"))
        let full = writer.yours
        #expect(throws: YourWords.Problem.full) { try writer.yours.add("another") }
        #expect(writer.yours == full)
        try writer.yours.add("word1", isPinned: true)
        #expect(writer.yours.entries.count == YourWords.mostEntries)
        #expect(try YourWords(full.data) == full)
    }

    /// Catches a file that grows with each forgotten word, and a new one that is not kept.
    @Test mutating func theOldestForgottenWordGoesFirst() throws {
        let word = { (number: Int) in
            MemoryItem(
                kind: .word, text: "word\(number)", emoji: nil, was: [], typed: 3, spoken: 0, isPinned: false,
                isAddedByUser: false, isShown: true, isOffered: true, isQuestion: false)
        }
        for number in 0...YourWords.mostForgotten { writer.yours.forget(word(number)) }
        #expect(!writer.yours.hides("word0") && writer.yours.hides("word1"))
        #expect(writer.yours.hides("word\(YourWords.mostForgotten)"))
        #expect(try YourWords(writer.yours.data) == writer.yours)
    }

    enum Order: CaseIterable { case correctedFirst, forgottenFirst, correctedAgain }

    /// The mark is made from one spelling, and the files can have another. Catches something forgotten that can still be
    /// read, that goes on counting, or that comes back under its new name.
    @Test(arguments: ["velvet thundar", "velvet thundar over", "🎉 thundar"], Order.allCases)
    mutating func whatIsForgottenIsForgottenInEachSpelling(key: String, order: Order) throws {
        try writer.type("velvet thundar over mountains", times: 6)
        try writer.say("velvet thundar over mountains", times: 6)
        var counts = [try MemoryCounts(writer.typed), try MemoryCounts(writer.spoken)]
        for index in counts.indices { counts[index].apply(.emoji("🎉 thundar")) }
        (writer.typed, writer.spoken) = (counts[0].data(), counts[1].data())
        #expect(writer.lines(with: key, in: writer.typed).count > 0)
        #expect(writer.lines(with: key, in: writer.spoken).count > 0)

        func item(_ name: String) throws -> MemoryItem? {
            let name = writer.yours.corrected(name)
            return try writer.memory.items(with: vocabulary).first { $0.name == name }
        }
        func correct(to text: String) throws {
            try writer.yours.save(try #require(try item("thundar")), as: text, isPinned: false)
        }
        if order != .forgottenFirst { try correct(to: "Thunder") }
        writer.yours.forget(try #require(try item(key)))
        if order == .forgottenFirst { try correct(to: "Thunder") }
        if order == .correctedAgain { try correct(to: "Thundra") }

        #expect(try item(key) == nil)
        writer.yours = try YourWords(writer.yours.data)
        #expect(try MemoryCounts(writer.typed).has(where: writer.yours.hides))
        writer.spoken = try Memory.spokenWithoutForgotten(writer.spoken, yours: writer.yours.data)
        let spellings = ["thundar", "thunder", "thundra"]
        for spelling in spellings {
            try writer.type("velvet \(spelling) over mountains", times: 5)
            try writer.say("velvet \(spelling) over mountains", times: 5)
            var (keys, counts) = (MemoryLearner(), try MemoryCounts(writer.typed))
            for _ in 0..<2 { _ = keys.learn(emoji: "🎉", for: spelling, in: &counts, yours: writer.yours) }
            writer.typed = counts.data()
        }
        for file in [writer.typed, writer.spoken] {
            for spelling in spellings where order == .correctedAgain || spelling != "thundra" {
                let text = key.replacing("thundar", with: spelling)
                #expect(writer.lines(with: text, in: file).isEmpty, "\(text)")
                #expect(writer.lines(with: spelling, in: file).count > 0, "the word itself stays")
            }
        }
        #expect(try item(key) == nil)

        // By hand, it comes back in each spelling.
        let wanted = order == .correctedAgain ? "Thundra" : "Thunder"
        if key.hasPrefix("🎉") {
            try writer.yours.add(wanted, emoji: "🎉")
        } else {
            try writer.yours.add(key.replacing("thundar", with: wanted))
        }
        #expect(try item(key) != nil && !writer.yours.hides(key))
    }

    /// Catches a damaged file that counts as "nothing was forgotten".
    @Test func aFileThatCannotBeReadIsNotEmpty() throws {
        for text in ["", "{", #"{"v":1}"#, #"{"v":1,"salt":"a1","words":[],"forgotten":["what"]}"#] {
            #expect(throws: MemoryError.damaged) { try YourWords(Data(text.utf8)) }
        }
        #expect(throws: MemoryError.newerVersion) { try Memory(yours: Data(#"{"v":2,"words":7}"#.utf8)) }
        #expect(try YourWords(nil).entries.isEmpty)
    }
}

/// What the page lists.
@Suite struct MemoryItemTests {
    private var writer = MemoryWriter()

    /// Catches a page full of "the" and "and", and a search that does not find them.
    @Test mutating func ordinaryEnglishIsOnlyFound() throws {
        try writer.type("please bring Nethmi the garden chair", times: 5)
        let items = try writer.memory.items(with: vocabulary)
        #expect(items.filter { $0.isShown && $0.kind == .word }.map(\.text) == ["Nethmi"])
        #expect(items.search("gard").first?.text == "garden")
        #expect(items.search("NETH").first?.text == "Nethmi")
        #expect(items.search("nethmi").contains { $0.text == "bring Nethmi" })
        #expect(items.search(" ").isEmpty)
        #expect(items.filter { $0.isShown && $0.kind == .next }.contains { $0.text == "bring Nethmi" })
        #expect(!items.filter(\.isShown).contains { $0.text == "please bring" })
    }

    /// Catches "let me" beside "let me know", and "let me know" lost because of one longer sentence.
    @Test mutating func aPartOfALongerPhraseIsNotShownBesideIt() throws {
        try writer.type("velvet thunder over mountains", times: 12)
        func shown() throws -> [String] {
            try writer.memory.items(with: vocabulary).filter { $0.kind == .phrase && $0.isShown }.map(\.text)
        }
        #expect(try shown() == ["velvet thunder over mountains"])
        try writer.type("velvet thunder over", times: 12)
        #expect(try Set(shown()) == ["velvet thunder over", "velvet thunder over mountains"])
    }

    /// Speech recognition invents words. Catches one that is offered before anybody has said that it is right, one that is
    /// asked about for ever, and a name that the user has typed.
    @Test mutating func aWordThatWasOnlyHeardIsAQuestion() throws {
        try writer.say("call Carsun and Nethmi tomorrow", times: 2)
        #expect(try writer.memory.items(with: vocabulary).questions.isEmpty, "twice is not enough to ask")
        try writer.say("call Carsun and Nethmi tomorrow", times: 1)
        try writer.type("nethmi")
        let items = try writer.memory.items(with: vocabulary)
        #expect(items.questions.map(\.text) == ["Carsun"], "one use on the keys is an answer")
        let question = items.questions[0]
        #expect(!question.isShown && !question.isOffered && question.spoken == 3)
        #expect(!items.contains { $0.text == "call Carsun" && $0.isShown })

        var right = writer
        try right.yours.confirm(question)
        #expect(try right.item("Carsun")?.isOffered == true)
        #expect(try right.memory.items(with: vocabulary).questions.isEmpty)
        writer.yours.forget(question)
        try writer.say("call Carsun tomorrow", times: 4)
        #expect(try writer.memory.items(with: vocabulary).questions.isEmpty)
    }

    /// What the user adds is there at once, and is counted under one name later.
    @Test mutating func addedWordsAreThereAtOnce() throws {
        try writer.yours.add("Kohomada")
        try writer.yours.add("kind regards", isPinned: true)
        try writer.yours.add("check", emoji: "✅")
        let items = try writer.memory.items(with: vocabulary)
        #expect(items.count == 3 && items.allSatisfy { $0.isShown && $0.isOffered && $0.isAddedByUser })
        #expect(Set(items.map(\.kind)) == [.word, .phrase, .emoji])
        #expect(Set(items.map(\.id)).count == 3)
        try writer.type("kohomada oya, kind regards", times: 3)
        #expect(try writer.item("Kohomada")?.typed == 3)
        #expect(try writer.item("kind regards")?.kind == .phrase)
        #expect(try writer.item("kind regards")?.typed == 3)
    }

    /// Catches a file with a dictation that had no words, or that is written again for nothing.
    @Test func aDictationWithoutWordsChangesNothing() throws {
        var learner = DictationLearner()
        #expect(learner.learn("12:30, 4711", in: try Memory(), with: vocabulary) == nil)
        #expect(learner.learn("Hello you", in: try Memory(), with: vocabulary) != nil)
    }
}
