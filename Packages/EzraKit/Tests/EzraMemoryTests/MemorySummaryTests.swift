import Foundation
import Testing

@testable import EzraFormatting
@testable import EzraMemory

/// The app's own texts, as its build makes them from the string catalog.
private let appTexts: Bundle = {
    let root = URL(filePath: #filePath).appending(path: "../../../../..").standardized
    let folder = FileManager.default.temporaryDirectory.appending(path: "texts-\(UUID().uuidString)")
    let tool = Process()
    tool.executableURL = URL(filePath: "/usr/bin/xcrun")
    tool.arguments = [
        "xcstringstool", "compile", "--output-directory", folder.path,
        root.appending(path: "App/EzraApp/Localizable.xcstrings").path,
    ]
    try! tool.run()
    tool.waitUntilExit()
    return Bundle(path: folder.path)!
}()
private let english = Locale(identifier: "en_GB")

/// The lists of the keyboard.
let vocabulary: Vocabulary = {
    let folder = URL(filePath: #filePath).appending(path: "../../../../../Keyboard/EzraKeyboard/Words")
        .standardized
    func read(_ name: String) -> Data { try! Data(contentsOf: folder.appending(path: name)) }
    return Vocabulary(words: read("words.txt"), nextWords: read("next-words.txt"))
}()

/// What the user has added. The words are made up.
private func items(_ entries: [(text: String, emoji: String?)]) throws -> [MemoryItem] {
    var memory = try Memory()
    for entry in entries { try memory.yours.add(entry.text, emoji: entry.emoji) }
    return memory.items(with: vocabulary)
}

extension MemorySummary.Sentence {
    /// As the user reads it.
    fileprivate var text: String {
        pieces(bundle: appTexts, locale: english).map {
            switch $0 {
            case .plain(let word): word
            case .item(let item, let before, let after):
                before + [item.text, item.emoji].compactMap(\.self).joined(separator: " ") + after
            }
        }.joined(separator: " ")
    }
}

@Suite struct MemorySummaryTests {
    private func sentences(_ entries: [(String, String?)]) throws -> [String] {
        MemorySummary(try items(entries), words: 0, unknown: 0).sentences.map(\.text)
    }

    /// Catches "Words that are yours: ." and a card with nothing in it.
    @Test func withoutEntriesThereIsNoSentence() throws {
        #expect(try sentences([]).isEmpty)
    }

    /// Catches "Words" for one word, a list without "and", and a full stop that floats behind a space.
    @Test func eachNumberReadsRight() throws {
        #expect(try sentences([("machan", nil)]) == ["A word that is yours: machan."])
        #expect(
            try sentences([("machan", nil), ("gedara", nil)]) == ["Words that are yours: gedara and machan."])
        #expect(
            try sentences([("machan", nil), ("gedara", nil), ("oyata", nil)])
                == ["Words that are yours: gedara, machan and oyata."])
        #expect(try sentences([("on my way", nil)]) == ["You often say on my way."])
        #expect(
            try sentences([("on my way", nil), ("let me know", nil)])
                == ["You often say let me know and on my way."])
        #expect(
            try sentences([("ela", "👍"), ("congrats", "🎉")]) == ["Your emoji: congrats 🎉 and ela 👍."])
    }

    /// Catches "1 times", and a text that has lost its plural form in the catalog.
    @Test func textsWithANumberReadRight() throws {
        func item(typed: Int, spoken: Int) throws -> MemoryItem? {
            func file(_ uses: Int) -> Data? {
                uses == 0 ? nil : Data("memory 1 1f 900\nn 90 0\nw machan \(uses) 0\n".utf8)
            }
            return try Memory(typed: file(typed), spoken: file(spoken)).items(with: vocabulary).first
        }
        func texts(typed: Int, spoken: Int) throws -> [String?] {
            let item = try item(typed: typed, spoken: spoken)
            return [
                item?.origin(bundle: appTexts, locale: english),
                item?.history(bundle: appTexts, locale: english),
            ]
        }
        #expect(try texts(typed: 1, spoken: 0) == ["1 time, typed", "Used once: 1 typed, 0 spoken."])
        #expect(try texts(typed: 0, spoken: 2) == ["2 times, spoken", "Used 2 times: 0 typed, 2 spoken."])
        #expect(
            try texts(typed: 48, spoken: 16)
                == ["64 times, typed and spoken", "Used 64 times: 48 typed, 16 spoken."])
        let added = try items([("machan", nil)])
        #expect(added.first?.history(bundle: appTexts, locale: english) == "Added by you, and not used yet.")
        func seeAll(_ count: Int) throws -> String {
            let entries = (0..<count).map { ("v\(Array("bcdfghk")[$0])ano", String?.none) }
            return MemorySummary(try items(entries), words: 0, unknown: 0)
                .seeAll(bundle: appTexts, locale: english)
        }
        #expect(
            try [1, 2, 7].map(seeAll) == [
                "See the list with 1 entry", "See all 2 entries", "See all 7 entries",
            ])
    }

    /// Catches a page that says nothing was learned, and has no way to the search, while words are stored. One of them can
    /// be a password.
    @Test func ordinaryWordsAreNotNothing() throws {
        func summary(_ lines: String) throws -> MemorySummary {
            let memory = try Memory(typed: Data("memory 1 1f 900\n\(lines)".utf8))
            return MemorySummary(memory.items(with: vocabulary), words: 900, unknown: 0)
        }
        #expect(try summary("").isEmpty)
        let ordinary = try summary("w window 9 0\nw river 4 0\n")
        #expect(ordinary.count == 0 && ordinary.sentences.isEmpty && !ordinary.isEmpty)
        #expect(ordinary.seeAll(bundle: appTexts, locale: english) == "See all")
    }

    /// Catches a page that grows with every word, and one that leaves a kind out.
    @Test func manyEntriesStayAFewLines() throws {
        let letters = Array("bcdfghklmn")
        var entries: [(String, String?)] = []
        for first in letters {
            for second in letters.prefix(5) {
                let word = "v\(first)a\(second)o"
                entries += [(word, nil), ("so \(word) then", nil), (word, "🎉")]
            }
        }
        let summary = MemorySummary(try items(entries), words: 0, unknown: 0)
        #expect(summary.count == 150)
        #expect(summary.sentences.map(\.items.count) == [10, 5, 5])
        for sentence in summary.sentences {
            let found = sentence.pieces(bundle: appTexts, locale: english).compactMap { piece in
                if case .item(let item, _, _) = piece { item } else { nil }
            }
            #expect(found == sentence.items, "each entry is a button of its own, in this order")
        }
    }

    /// Two words that were counted together are no phrase that somebody has added.
    @Test func pairsHaveASentenceOfTheirOwn() throws {
        func sentence(_ pairs: [String]) throws -> [String] {
            let lines = pairs.flatMap { pair in
                ["p \(pair) 9 0"] + pair.split(separator: " ").map { "w \($0) 9 0" }
            }
            let typed = (["memory 1 1f 900", "n 90 0"] + lines).joined(separator: "\n")
            let items = try Memory(typed: Data(typed.utf8)).items(with: vocabulary)
            return MemorySummary(items, words: 0, unknown: 0).sentences.filter { $0.kind == .next }.map(
                \.text)
        }
        #expect(try sentence(["ela machan"]) == ["Two words that go together: ela machan."])
        #expect(
            try sentence(["ela machan", "oya kohomada"])
                == ["These go together: ela machan and oya kohomada."])
    }

    /// Catches a new word at the end of a long list, where nobody sees that it was saved.
    @Test func whatTheUserWantsComesFirst() throws {
        let lines = (0..<12).map { "w v\(Array("bcdfghklmnpr")[$0])ano \(20 - $0) 0" }
        let typed = Data((["memory 1 1f 900", "n 90 0"] + lines).joined(separator: "\n").utf8)
        var memory = try Memory(typed: typed)
        try memory.yours.add("machan")
        try memory.yours.add("gedara", isPinned: true)
        let sentence = MemorySummary(memory.items(with: vocabulary), words: 0, unknown: 0).sentences.first
        #expect(sentence?.items.prefix(3).map(\.text) == ["gedara", "machan", "vbano"])
    }

    /// Catches a judgement about somebody's language after ten words, and a division by nothing.
    @Test func theMixtureOfLanguages() {
        func mixture(_ unknown: Int, of words: Int) -> MemorySummary.Mixture? {
            MemorySummary([], words: words, unknown: unknown).mixture
        }
        #expect(mixture(0, of: 0) == nil)
        #expect(mixture(9, of: 10) == nil)
        #expect(mixture(0, of: 1_000) == .english)
        #expect(mixture(250, of: 1_000) == .oneIn(4))
        #expect(mixture(480, of: 1_000) == .oneIn(2))
        #expect(mixture(700, of: 1_000) == .mostlyOther)
    }

    /// Catches a chart with a single bar, and shares that are ten times too high.
    @Test func theChartNeedsTwoBlocks() {
        #expect(MemoryProgress(offeredByThousand: []) == .tooEarly(first: nil))
        #expect(MemoryProgress(offeredByThousand: [384]) == .tooEarly(first: 38))
        #expect(MemoryProgress(offeredByThousand: [384, 570]) == .blocks([38, 57]))
    }
}

@Suite struct GlossaryCorrectionTests {
    private typealias Entry = Glossary.Entry

    /// Catches a list that is refused because it has the word twice, and one where the older entry still wins.
    @Test func aCorrectionReachesEveryDictation() throws {
        var entries = [Entry(spoken: "whisper kit", replacement: "WhisperKit")]
        entries = entries.correcting("Carsun", to: "Carson")
        #expect(try Glossary(entries: entries).apply(to: "Ask carsun.") == "Ask Carson.")
        // The user changes his mind. What speech recognition writes is still the first spelling.
        entries = entries.correcting("Carson", to: "Karsten")
        #expect(
            try Glossary(entries: entries).apply(to: "Ask Carsun or Carson.") == "Ask Karsten or Karsten.")
        entries = entries.correcting("carson", to: "Carsten")
        #expect(try Glossary(entries: entries).apply(to: "Ask Carson.") == "Ask Carsten.")
        #expect(entries.first == Entry(spoken: "whisper kit", replacement: "WhisperKit"))
    }
}

private struct NoChecker: SpellingChecker {
    func isWord(_ word: String) async -> Bool? { nil }
    func completions(of word: String) async -> [String] { [] }
    func guesses(for word: String) async -> [String] { [] }
}

@MainActor @Suite struct DemoMemoryTests {
    private let directory = FileManager.default.temporaryDirectory.appending(
        path: "demo-\(UUID().uuidString)")

    private func demo() async throws -> MemoryLibrary {
        let library = try MemoryLibrary.demo(in: directory, vocabulary: vocabulary)
        await library.refresh()
        return library
    }

    /// Catches made-up files that the real reader skips line by line: the page would then be empty in every picture.
    @Test func everyPartOfThePageHasSomething() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = try await demo()
        let memory = try #require(library.memory)
        #expect(library.items.questions.map(\.text) == ["Carsun", "Netmi"])
        let summary = MemorySummary(
            library.items, words: memory.typedWords + memory.spokenWords, unknown: memory.unknownWords)
        #expect(summary.sentences.map(\.kind) == [.word, .phrase, .next, .emoji])
        #expect(summary.sentences.first?.items.first?.text == "Nethmi")
        #expect(summary.mixture == .oneIn(5))
        #expect(
            MemoryProgress(offeredByThousand: memory.offeredByThousand)
                == .blocks([38, 41, 45, 47, 50, 53, 55, 57]))
    }

    /// The list shows in colour what the keyboard offers behind the grey words. Catches a list that promises it one word
    /// too early.
    @Test func theListPromisesOnlyWhatTheKeyboardOffers() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = try await demo()
        try library.add("talk soon then")
        await library.finish()
        var suggester = WordSuggester(vocabulary: vocabulary)
        suggester.memory = library.memory
        let several = library.items.filter { $0.isShown && ($0.kind == .phrase || $0.kind == .next) }
        #expect(several.contains { $0.kind == .phrase } && several.contains { $0.kind == .next })
        for item in several {
            let halves = try #require(item.halves)
            #expect("\(halves.typed) \(halves.offered)" == item.text)
            let context = try #require(
                WordContext(.init(before: "Well, \(halves.typed) ", after: "", field: nil)))
            let offers = await suggester.suggestions(for: context, asking: NoChecker())
            #expect(([offers.phrase] + offers.words).contains { $0?.text == halves.offered }, "\(item.text)")
        }
        #expect(library.items.first { $0.text == "Nethmi" }?.halves == nil)
        #expect(library.items.first { $0.kind == .emoji }?.halves?.offered == "🎉")
    }

    /// Catches what one test has changed in the pictures of the next.
    @Test func eachStartBeginsAnew() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = try await demo()
        #expect(first.erase(now: .now))
        await first.finish()
        #expect(first.items.isEmpty)
        #expect(try await demo().items.isEmpty == false)
    }
}
