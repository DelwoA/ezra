import Foundation

/// What `typed.txt` or `spoken.txt` holds: how often each word was used, which word followed, and nothing of the texts.
///
/// Every line stands alone, so a damaged one costs no more than itself:
///
///     memory 1 <salt> <finished words>
///     n <words that no English list knows> <offered in the first thousand> <in the second>…
///     w <word> <uses> <last use> [<usual capitals>] [!]
///     p <two words> <uses> <last use>
///     g <three to five words> <uses> <last use>
///     e <emoji> <one to three words> <uses> <last use>
///     f <last use> <code>…       words that were used once
///     c <last use> <code>…       phrases that were seen once
///
/// "Last use" is not a date: it counts in thousands of finished words. The lines are sorted by what they hold, so their
/// order says nothing about when something was written.
struct MemoryCounts: Equatable, Sendable {
    struct Use: Equatable, Sendable {
        var uses: Int
        /// The thousand in which it was used last.
        var last: Int

        fileprivate mutating func count(at thousand: Int) {
            uses += 1
            last = thousand
        }
    }

    struct Word: Equatable, Sendable {
        var use: Use
        /// How it is usually written where no sentence begins. Nil for small letters.
        var capitals: String?
        /// How sure that is. It is not saved, so after a start two uses in a row can still change it.
        var votes = 1
        /// The user has taken it from the bar, so it is no slip.
        var isChosen = false
    }

    /// One thing that a finished word changes. The keyboard holds the last ones and repeats them on the file as it is by
    /// then, because another keyboard may have written it.
    enum Change: Equatable, Sendable {
        case finished(isUnknown: Bool, wasOffered: Bool)
        /// A word that was used once. Only its code is kept.
        case wordOnce(String)
        /// - Parameter written: nil if its capitals say nothing.
        case word(String, written: String?, isChosen: Bool)
        case pair(String)
        case phraseOnce(String)
        case phrase(String)
        /// - Parameter emoji: the emoji, a space, and the words that it was taken for.
        case emoji(String)
    }

    static let mostWords = 3_000
    static let mostPairs = 6_000
    static let mostPhrases = 400
    static let mostEmoji = 200
    static let wordsForEmoji = 1...3
    static let mostWordCodes = 8_000
    static let mostPhraseCodes = 2_000
    static let mostThousands = 20
    /// Far less than a reader takes, so that nobody writes a file that is then refused.
    static let longestFile = 512_000
    /// In thousands of finished words. After that, a word that was used once counts as never used.
    private static let codeLifetime = 10
    /// In thousands. After so many, a use is worth half.
    private static let halfLife = 30.0
    private static let mostVotes = 4

    private(set) var salt = MemoryKey.newSalt()
    /// How many words the user has finished.
    private(set) var finished = 0
    /// How many of them are in no English list.
    private(set) var unknown = 0
    /// Of each thousand finished words, how many the bar had offered. The last one is still counting.
    private(set) var offered = [0]
    private(set) var words: [String: Word] = [:]
    /// Two words with a space between them, as in a phrase.
    private(set) var pairs: [String: Use] = [:]
    private(set) var phrases: [String: Use] = [:]
    private(set) var emoji: [String: Use] = [:]
    /// The thousand in which each was used.
    private(set) var wordCodes: [UInt32: Int] = [:]
    private(set) var phraseCodes: [UInt32: Int] = [:]

    init() {}

    var thousand: Int { finished / 1000 }

    func code(_ key: String) -> UInt32 { UInt32(truncatingIfNeeded: MemoryKey.code(key, salt: salt)) }

    /// Whether the word was used at all, if only once.
    func hasSeen(_ word: String) -> Bool { words[word] != nil || wordCodes[code(word)] != nil }

    /// Whether the file says all these words openly. A single letter needs no line of its own.
    func canRead(_ words: some Sequence<String>) -> Bool {
        words.allSatisfy { self.words[$0] != nil || MemoryKey.isLetter($0) }
    }

    /// The words in the shape of the other tables.
    var wordUses: some Sequence<(key: String, value: Use)> { words.lazy.map { ($0, $1.use) } }

    /// How much the uses count by now.
    func worth(_ use: Use) -> Double {
        Double(use.uses) * pow(0.5, Double(thousand - use.last) / Self.halfLife)
    }

    // MARK: Counting

    mutating func apply(_ change: Change) {
        let now = thousand
        // Of something that was used once, there was only a code.
        let once = Use(uses: 1, last: now)
        switch change {
        case .finished(let isUnknown, let wasOffered):
            finished += 1
            if isUnknown { unknown += 1 }
            if wasOffered { offered[offered.count - 1] += 1 }
            if finished.isMultiple(of: 1000) { offered = offered.suffix(Self.mostThousands) + [0] }
        case .wordOnce(let key) where words[key] == nil: wordCodes[code(key)] = now
        // Another keyboard has counted it since.
        case .wordOnce(let key): words[key]?.use.count(at: now)
        case .word(let key, let written, let isChosen):
            wordCodes[code(key)] = nil
            var word = words[key] ?? Word(use: once, votes: 0)
            word.use.count(at: now)
            if let written { word.vote(for: written == key ? nil : written, atMost: Self.mostVotes) }
            if isChosen { word.isChosen = true }
            words[key] = word
        case .pair(let key): pairs[key, default: once].count(at: now)
        case .phraseOnce(let key) where phrases[key] == nil: phraseCodes[code(key)] = now
        case .phraseOnce(let key), .phrase(let key):
            phraseCodes[code(key)] = nil
            phrases[key, default: once].count(at: now)
        case .emoji(let key):
            wordCodes[code(key)] = nil
            emoji[key, default: once].count(at: now)
        }
    }

    // MARK: Less of it

    /// Drops all that the user wants forgotten.
    ///
    /// - Parameter isForgotten: gets each word, pair and phrase, and each emoji with its words.
    mutating func drop(where isForgotten: (String) -> Bool) {
        words = words.filter { !isForgotten($0.key) }
        pairs = pairs.filter { !isForgotten($0.key) }
        phrases = phrases.filter { !isForgotten($0.key) }
        emoji = emoji.filter { !isForgotten($0.key) }
    }

    /// For each thousand of finished words. Drops what is old, slips, and the least useful of what is too much.
    ///
    /// - Parameter isRight: whether a list or the user knows the word, so that it is no slip.
    mutating func tidy(isRight: (String) -> Bool) {
        let now = thousand
        wordCodes = wordCodes.filter { now - $0.value <= Self.codeLifetime }
        phraseCodes = phraseCodes.filter { now - $0.value <= Self.codeLifetime }
        dropSlips(isRight: isRight)
        shrink(to: 1)
    }

    /// - Parameter share: of what each kind may have at most.
    private mutating func shrink(to share: Double) {
        func most(_ count: Int) -> Int { Int(Double(count) * share) }
        words = words.best(most(Self.mostWords)) { worth($0.use) }
        // Nothing says a word that has no line of its own.
        pairs = pairs.filter { canRead(MemoryKey.words(of: $0.key)) }.best(most(Self.mostPairs), by: worth)
        phrases = phrases.filter { canRead(MemoryKey.words(of: $0.key)) }
            .best(most(Self.mostPhrases), by: worth)
        emoji = emoji.best(most(Self.mostEmoji), by: worth)
        // The youngest.
        wordCodes = wordCodes.best(most(Self.mostWordCodes), by: Double.init)
        phraseCodes = phraseCodes.best(most(Self.mostPhraseCodes), by: Double.init)
    }

    /// A word that is one slip away from one that is used this much more often was no word.
    private static let slipRatio = 20
    private static let shortestSlip = 4

    private mutating func dropSlips(isRight: (String) -> Bool) {
        // The rarest word with a line has two uses.
        let common = words.filter { $0.value.use.uses >= 2 * Self.slipRatio }
            .map { (letters: Array($0.key.utf8), uses: $0.value.use.uses) }
        guard !common.isEmpty else { return }
        words = words.filter { key, word in
            // "Andy" is close to "and", but nobody writes a slip with a capital.
            guard !word.isChosen, word.capitals == nil, key.count >= Self.shortestSlip,
                WordContext.hasOnlyEnglishLetters(key)
            else {
                return true
            }
            let typo = Typo(key)
            let isSlip = common.contains {
                $0.uses >= Self.slipRatio * word.use.uses && typo.isOneSlip(from: $0.letters)
            }
            return !isSlip || isRight(key)
        }
    }

    // MARK: The file

    private static let name = "memory"
    private static let version = 1
    private static let chosen = "!"

    /// A file without a first line that can be read counts as empty, and its writer replaces it. Throws for a file of a
    /// later build.
    init(_ data: Data?) throws(MemoryError) {
        guard let data else { return }
        var lines = String(decoding: data, as: UTF8.self).utf8.split(separator: UInt8(ascii: "\n"))
            .makeIterator()
        guard let first = lines.next()?.fields, first.count >= 2, first[0] == Self.name,
            let version = Int(first[1])
        else { return }
        guard version <= Self.version else { throw .newerVersion }
        guard first.count == 4, let salt = UInt64(first[2], radix: 16), let finished = Self.count(first[3])
        else {
            return
        }
        (self.salt, self.finished) = (salt, finished)
        while let line = lines.next() { read(line.fields) }
    }

    /// Skips what cannot be right.
    private mutating func read(_ fields: [Substring]) {
        guard let kind = fields.first, fields.count > 2 else { return }
        switch kind {
        case "n":
            let numbers = fields.dropFirst().compactMap(Self.count)
            guard numbers.count == fields.count - 1 else { return }
            unknown = min(numbers[0], finished)
            offered = numbers.dropFirst().suffix(Self.mostThousands + 1).map { min($0, 1000) }
        case "w":
            guard fields.count >= 4, MemoryKey.isWord(fields[1]), let use = use(fields[2...3]) else {
                return
            }
            let rest = fields[4...]
            let capitals = rest.first { $0 != Self.chosen }.map(String.init)
            let key = String(fields[1])
            guard capitals.map({ MemoryKey.key($0) == key }) != false else { return }
            words[key] = Word(use: use, capitals: capitals, isChosen: rest.contains(Substring(Self.chosen)))
        case "p", "g", "e":
            let names = fields[1..<max(1, fields.count - 2)]
            guard let use = use(fields.suffix(2)) else { return }
            let words = kind == "e" ? names.dropFirst() : names
            // Most of them have a line before this one, and looking there is far quicker.
            guard
                words.allSatisfy({
                    self.words[String($0)] != nil || MemoryKey.isWord($0) || MemoryKey.isLetter($0)
                })
            else { return }
            let key = names.joined(separator: " ")
            switch (kind, words.count) {
            case ("p", 2): pairs[key] = use
            case ("g", MemoryKey.wordsInPhrase): phrases[key] = use
            case ("e", Self.wordsForEmoji): emoji[key] = use
            default: break
            }
        case "f", "c":
            guard let last = Self.count(fields[1]) else { return }
            for code in fields[2...].lazy.compactMap({ UInt32($0, radix: 16) }) {
                if kind == "f" {
                    wordCodes[code] = min(last, thousand)
                } else {
                    phraseCodes[code] = min(last, thousand)
                }
            }
        default: break
        }
    }

    /// Nobody writes more words than this. A damaged number must not become one that cannot be counted on.
    private static let mostUses = 1_000_000_000

    private static func count(_ field: Substring) -> Int? {
        Int(field).flatMap { $0 >= 0 ? min($0, mostUses) : nil }
    }

    private func use(_ fields: ArraySlice<Substring>) -> Use? {
        guard let uses = fields.first.flatMap(Self.count), let last = fields.last.flatMap(Self.count),
            uses > 0
        else {
            return nil
        }
        return Use(uses: uses, last: min(last, thousand))
    }

    /// The whole file. Never one that is too large to be read: the least useful goes until it fits.
    mutating func data() -> Data {
        if words.count > Self.mostWords * 11 / 10 || pairs.count > Self.mostPairs * 11 / 10
            || phrases.count > Self.mostPhrases * 11 / 10 || emoji.count > Self.mostEmoji * 11 / 10
            || wordCodes.count > Self.mostWordCodes * 11 / 10
            || phraseCodes.count > Self.mostPhraseCodes * 11 / 10
        {
            shrink(to: 1)
        }
        var share = 1.0
        while true {
            let data = Data(text.utf8)
            if data.count <= Self.longestFile { return data }
            share -= 0.1
            shrink(to: share)
        }
    }

    private var text: String {
        var lines = ["\(Self.name) \(Self.version) \(String(salt, radix: 16)) \(finished)"]
        lines.append((["n", "\(unknown)"] + offered.map(String.init)).joined(separator: " "))
        lines += words.sorted { $0.key < $1.key }.map { key, word in
            "w \(key) \(word.use.uses) \(word.use.last)" + (word.capitals.map { " " + $0 } ?? "")
                + (word.isChosen ? " " + Self.chosen : "")
        }
        for (kind, uses) in [("p", pairs), ("g", phrases), ("e", emoji)] {
            lines += uses.sorted { $0.key < $1.key }.map { "\(kind) \($0) \($1.uses) \($1.last)" }
        }
        for (kind, codes) in [("f", wordCodes), ("c", phraseCodes)] {
            let ages = Dictionary(grouping: codes, by: \.value).sorted { $0.key < $1.key }
            lines += ages.map { last, codes in
                "\(kind) \(last) "
                    + codes.map(\.key).sorted().map { String($0, radix: 16) }.joined(separator: " ")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

extension MemoryCounts.Word {
    /// The usual way wins, and not the last one.
    fileprivate mutating func vote(for written: String?, atMost most: Int) {
        if written == capitals {
            votes = min(votes + 1, most)
        } else if votes > 0 {
            votes -= 1
        } else {
            capitals = written
            votes = 1
        }
    }
}

extension Substring.UTF8View {
    fileprivate var fields: [Substring] { split(separator: UInt8(ascii: " ")).map { Substring($0) } }
}

extension Dictionary where Key: Comparable {
    fileprivate func best(_ count: Int, by worth: (Value) -> Double) -> [Key: Value] {
        guard self.count > count else { return self }
        let sorted = map { (worth: worth($0.value), entry: $0) }.sorted {
            $0.worth != $1.worth ? $0.worth > $1.worth : $0.entry.key < $1.entry.key
        }
        return Dictionary(uniqueKeysWithValues: sorted.prefix(count).map { ($0.entry.key, $0.entry.value) })
    }
}
