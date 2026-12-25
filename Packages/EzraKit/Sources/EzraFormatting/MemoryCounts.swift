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
    struct Use: Counted, Equatable, Sendable {
        var uses: Int
        /// The thousand in which it was used last.
        var last: Int

        var use: Use { self }

        fileprivate mutating func count(at thousand: Int) {
            uses += 1
            last = thousand
        }
    }

    struct Word: Counted, Equatable, Sendable {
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
    private(set) var words = WordTable<Word>()
    /// Two words with a space between them, as in a phrase.
    private(set) var pairs = WordTable<Use>()
    private(set) var phrases = WordTable<Use>()
    private(set) var emoji = WordTable<Use>()
    private(set) var wordCodes = CodeTable()
    private(set) var phraseCodes = CodeTable()

    init() {}

    var thousand: Int { finished / 1000 }

    func code(_ key: String) -> UInt32 { UInt32(truncatingIfNeeded: MemoryKey.code(key, salt: salt)) }

    /// Whether the word was used at all, if only once.
    func hasSeen(_ word: String) -> Bool { words[word] != nil || wordCodes[code(word)] != nil }

    /// Whether the file says all these words openly. A single letter needs no line of its own.
    func canRead(_ words: some Sequence<String>) -> Bool {
        words.allSatisfy { self.words[$0] != nil || MemoryKey.isLetter($0) }
    }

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
        case .wordOnce(let key): words.change(key, from: Word(use: once)) { $0.use.count(at: now) }
        case .word(let key, let written, let isChosen):
            wordCodes[code(key)] = nil
            words.change(key, from: Word(use: once, votes: 0)) {
                $0.use.count(at: now)
                if let written { $0.vote(for: written == key ? nil : written, atMost: Self.mostVotes) }
                if isChosen { $0.isChosen = true }
            }
        case .pair(let key): pairs.change(key, from: once) { $0.count(at: now) }
        case .phraseOnce(let key) where phrases[key] == nil: phraseCodes[code(key)] = now
        case .phraseOnce(let key), .phrase(let key):
            phraseCodes[code(key)] = nil
            phrases.change(key, from: once) { $0.count(at: now) }
        case .emoji(let key):
            wordCodes[code(key)] = nil
            emoji.change(key, from: once) { $0.count(at: now) }
        }
    }

    // MARK: Less of it

    /// Whether something is there that the user wants forgotten.
    ///
    /// - Parameter isForgotten: gets the letters of each word, pair and phrase, and each emoji with its words.
    func has(where isForgotten: (UnsafeRawBufferPointer) -> Bool) -> Bool {
        words.hasKey(where: isForgotten)
            || [pairs, phrases, emoji].contains { $0.hasKey(where: isForgotten) }
    }

    /// All that can be read, in every spelling that it was counted in.
    var keys: [String] { Array(words.keys) + Array(pairs.keys) + Array(phrases.keys) + Array(emoji.keys) }

    /// Drops all of that.
    mutating func drop(where isForgotten: (UnsafeRawBufferPointer) -> Bool) {
        words.removeKeys(where: isForgotten)
        pairs.removeKeys(where: isForgotten)
        phrases.removeKeys(where: isForgotten)
        emoji.removeKeys(where: isForgotten)
    }

    /// For each thousand of finished words. Drops what is old, slips, and the least useful of what is too much.
    ///
    /// - Parameter isRight: whether a list or the user knows the word, so that it is no slip.
    mutating func tidy(isRight: (String) -> Bool) {
        let now = thousand
        wordCodes.removeAll(before: now - Self.codeLifetime)
        phraseCodes.removeAll(before: now - Self.codeLifetime)
        dropSlips(isRight: isRight)
        shrink(to: 1)
    }

    /// - Parameter share: of what each kind may have at most.
    private mutating func shrink(to share: Double) {
        func most(_ count: Int) -> Int { Int(Double(count) * share) }
        let old = self
        words.keepBest(most(Self.mostWords)) { old.worth($0.use) }
        let new = self
        // Nothing says a word that has no line of its own.
        pairs.removeAll { !new.canRead(MemoryKey.words(of: $0.key)) }
        phrases.removeAll { !new.canRead(MemoryKey.words(of: $0.key)) }
        pairs.keepBest(most(Self.mostPairs), by: old.worth)
        phrases.keepBest(most(Self.mostPhrases), by: old.worth)
        emoji.keepBest(most(Self.mostEmoji), by: old.worth)
        wordCodes.keepYoungest(most(Self.mostWordCodes))
        phraseCodes.keepYoungest(most(Self.mostPhraseCodes))
    }

    /// A word that is one slip away from one that is used this much more often was no word.
    private static let slipRatio = 20
    private static let shortestSlip = 4

    private mutating func dropSlips(isRight: (String) -> Bool) {
        // The rarest word with a line has two uses.
        let common = words.filter { $0.value.use.uses >= 2 * Self.slipRatio }
            .map { (letters: Array($0.key.utf8), uses: $0.value.use.uses) }
        guard !common.isEmpty else { return }
        words.removeAll { key, word in
            // "Andy" is close to "and", but nobody writes a slip with a capital.
            guard !word.isChosen, word.capitals == nil, key.count >= Self.shortestSlip,
                WordContext.hasOnlyEnglishLetters(key)
            else {
                return false
            }
            let typo = Typo(key)
            let isSlip = common.contains {
                $0.uses >= Self.slipRatio * word.use.uses && typo.isOneSlip(from: $0.letters)
            }
            return isSlip && !isRight(key)
        }
    }

    // MARK: The file

    private static let name = "memory"
    private static let version = 1
    private static let chosen = "!"

    /// A file without a first line that can be read counts as empty, and its writer replaces it. Throws for a file of a
    /// later build.
    ///
    /// Reads the letters where they lie, because a copy of each line would cost the keyboard more than all that it keeps.
    init(_ data: Data?) throws(MemoryError) {
        guard let data else { return }
        let isNewer = data.withUnsafeBytes { file in
            var lines = Pieces(of: file, separator: UInt8(ascii: "\n"))
            let first = lines.next().map { Pieces(of: $0).map(\.text) } ?? []
            guard first.count >= 2, first[0] == Self.name, let version = Int(first[1]) else { return false }
            guard version <= Self.version else { return true }
            guard first.count == 4, let salt = UInt64(first[2], radix: 16),
                let finished = Self.count(first[3])
            else {
                return false
            }
            (self.salt, self.finished) = (salt, finished)
            reserve(for: lines)
            var fields: [UnsafeRawBufferPointer] = []
            while let line = lines.next() { read(line, into: &fields) }
            wordCodes.sort()
            phraseCodes.sort()
            return false
        }
        if isNewer { throw .newerVersion }
    }

    private mutating func reserve(for lines: Pieces) {
        var (words, pairs) = ((count: 0, letters: 0), (count: 0, letters: 0))
        for line in lines {
            switch line[0] {
            case UInt8(ascii: "w"): words = (words.count + 1, words.letters + line.count)
            case UInt8(ascii: "p"): pairs = (pairs.count + 1, pairs.letters + line.count)
            default: break
            }
        }
        // No file of ours has more, and a damaged one must not cost more.
        self.words.reserve(min(words.count, Self.mostWords * 11 / 10), letters: words.letters)
        self.pairs.reserve(min(pairs.count, Self.mostPairs * 11 / 10), letters: pairs.letters)
    }

    /// Skips what cannot be right.
    ///
    /// - Parameter fields: its memory is used again for each line.
    private mutating func read(_ line: UnsafeRawBufferPointer, into fields: inout [UnsafeRawBufferPointer]) {
        var rest = Pieces(of: line)
        guard let kind = rest.next(), kind.count == 1 else { return }
        if kind[0] == UInt8(ascii: "f") || kind[0] == UInt8(ascii: "c") {
            guard let last = rest.next().flatMap({ Self.count($0.text) }).map({ min($0, thousand) }) else {
                return
            }
            while let code = rest.next() {
                guard let code = UInt32(code.text, radix: 16) else { continue }
                if kind[0] == UInt8(ascii: "f") {
                    wordCodes.append(code, last: last)
                } else {
                    phraseCodes.append(code, last: last)
                }
            }
            return
        }
        fields.removeAll(keepingCapacity: true)
        while let field = rest.next() { fields.append(field) }
        switch kind[0] {
        case UInt8(ascii: "n"):
            let numbers = fields.compactMap { Self.count($0.text) }
            guard numbers.count == fields.count, numbers.count > 1 else { return }
            unknown = min(numbers[0], finished)
            offered = numbers.dropFirst().suffix(Self.mostThousands + 1).map { min($0, 1000) }
        case UInt8(ascii: "w"):
            guard fields.count >= 3, MemoryKey.mayBeWord(fields[0]), let use = use(fields[1], last: fields[2])
            else { return }
            let marks = fields[3...].map(\.text)
            let capitals = marks.first { $0 != Self.chosen }
            guard capitals.map({ MemoryKey.key($0) == fields[0].text }) != false else { return }
            words.set(
                fields[0], to: Word(use: use, capitals: capitals, isChosen: marks.contains(Self.chosen)))
        default:
            guard fields.count > 2, let use = use(fields[fields.count - 2], last: fields[fields.count - 1])
            else { return }
            let names = fields.dropLast(2)
            // The key is a part of the line, where that has one space between two words too.
            let length = names.reduce(names.count - 1) { $0 + $1.count }
            let words = kind[0] == UInt8(ascii: "e") ? names.dropFirst() : names
            guard let start = names.first?.baseAddress, let last = names.last,
                last.baseAddress == start + length - last.count,
                words.allSatisfy({ MemoryKey.mayBeWord($0) || MemoryKey.isLetter($0.text) })
            else { return }
            let key = UnsafeRawBufferPointer(start: start, count: length)
            switch (kind[0], words.count) {
            case (UInt8(ascii: "p"), 2): pairs.set(key, to: use)
            case (UInt8(ascii: "g"), MemoryKey.wordsInPhrase): phrases.set(key, to: use)
            case (UInt8(ascii: "e"), Self.wordsForEmoji): emoji.set(key, to: use)
            default: break
            }
        }
    }

    /// Nobody writes more words than this. A damaged number must not become one that cannot be counted on.
    private static let mostUses = 1_000_000_000

    private static func count(_ field: String) -> Int? {
        Int(field).flatMap { $0 >= 0 ? min($0, mostUses) : nil }
    }

    private func use(_ uses: UnsafeRawBufferPointer, last: UnsafeRawBufferPointer) -> Use? {
        guard let uses = Self.count(uses.text), let last = Self.count(last.text), uses > 0 else { return nil }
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
            let data = lines
            if data.count <= Self.longestFile { return data }
            share -= 0.1
            shrink(to: share)
        }
    }

    private var lines: Data {
        var file = Data()
        func add(_ line: String) { file.append(contentsOf: (line + "\n").utf8) }
        add("\(Self.name) \(Self.version) \(String(salt, radix: 16)) \(finished)")
        add((["n", "\(unknown)"] + offered.map(String.init)).joined(separator: " "))
        for (key, word) in words {
            add(
                "w \(key) \(word.use.uses) \(word.use.last)" + (word.capitals.map { " " + $0 } ?? "")
                    + (word.isChosen ? " " + Self.chosen : ""))
        }
        for (kind, uses) in [("p", pairs), ("g", phrases), ("e", emoji)] {
            for (key, use) in uses { add("\(kind) \(key) \(use.uses) \(use.last)") }
        }
        for (kind, codes) in [("f", wordCodes), ("c", phraseCodes)] {
            for (last, codes) in codes.byThousand {
                add("\(kind) \(last) " + codes.map { String($0, radix: 16) }.joined(separator: " "))
            }
        }
        return file
    }
}

/// Something that was used so often.
protocol Counted {
    var use: MemoryCounts.Use { get }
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

/// What lies between the separators, one after the other. `split` would first collect it all.
private struct Pieces: Sequence, IteratorProtocol {
    private let text: UnsafeRawBufferPointer
    private let separator: UInt8
    private var end = 0

    init(of text: UnsafeRawBufferPointer, separator: UInt8 = UInt8(ascii: " ")) {
        (self.text, self.separator) = (text, separator)
    }

    mutating func next() -> UnsafeRawBufferPointer? {
        while end < text.count, text[end] == separator { end += 1 }
        let start = end
        while end < text.count, text[end] != separator { end += 1 }
        return start < end ? UnsafeRawBufferPointer(rebasing: text[start..<end]) : nil
    }
}

extension UnsafeRawBufferPointer {
    fileprivate var text: String { String(decoding: self, as: UTF8.self) }
}
