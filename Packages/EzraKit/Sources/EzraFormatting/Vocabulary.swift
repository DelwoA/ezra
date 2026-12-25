import Foundation

/// Common English words: how common each is, and which usually follow each other. From the two files that
/// `scripts/update-words.py` makes.
public struct Vocabulary: Sendable {
    struct Word: Equatable, Sendable {
        /// As it is written: "tomorrow", "Monday", "I'm".
        let text: String
        /// Ten more is twice as common. Zero for a word that exists but is never offered.
        let level: Int
    }

    private let words: SortedLines
    private let nextWords: SortedLines

    public init(words: Data, nextWords: Data) {
        self.words = SortedLines(words)
        self.nextWords = SortedLines(nextWords)
    }

    /// - Parameter key: in lowercase, with straight apostrophes. This holds for every key here.
    func word(_ key: String) -> Word? {
        guard let value = words.value(for: key) else { return nil }
        let parts = value.split(separator: " ")
        guard let level = parts.first.flatMap({ Int($0) }) else { return nil }
        return Word(text: parts.count > 1 ? String(parts[1]) : key, level: level)
    }

    /// The most common longer words that start like this, most common first.
    func completions(of prefix: String, atMost count: Int) -> [Word] {
        var best: [Word] = []
        words.forEachLine(startingWith: prefix) { line in
            guard let entry = Entry(line), entry.key.count > prefix.utf8.count else { return }
            // Most lines end here, before any text is made.
            guard entry.level > (best.count < count ? 0 : best[count - 1].level) else { return }
            let position = best.firstIndex { $0.level < entry.level } ?? best.count
            best.insert(entry.word, at: position)
            if best.count > count { best.removeLast() }
        }
        return best
    }

    /// The words that somebody who typed this most likely meant, best first. How likely depends on how common a word
    /// is and on how easily the finger makes that mistake.
    func corrections(of typed: String, atMost count: Int) -> [Word] {
        let typo = Typo(typed)
        var best: [Word] = []
        words.forEachLine(startingWith: "") { line in
            guard let entry = Entry(line), entry.level > 0, let cost = typo.cost(of: entry.key) else {
                return
            }
            let likelihood = entry.level - cost
            guard likelihood > (best.count < count ? 0 : best[count - 1].level) else { return }
            let position = best.firstIndex { $0.level < likelihood } ?? best.count
            best.insert(Word(text: entry.word.text, level: likelihood), at: position)
            if best.count > count { best.removeLast() }
        }
        return best
    }

    /// The same letters with an apostrophe between two of them: "dont" and "don't".
    func withApostrophe(_ key: String) -> Word? {
        guard key.count > 1, !key.contains("'") else { return nil }
        return key.indices.dropFirst().compactMap { word("\(key[..<$0])'\(key[$0...])") }
            .max { $0.level < $1.level }
    }

    /// Two words that often stand together and lost the space between them: "alot" and "a lot".
    func withSpace(_ key: String) -> String? {
        for index in key.indices.dropFirst() {
            let (first, second) = (String(key[..<index]), String(key[index...]))
            guard
                followers(of: [first]).contains(second) || nextWords.value(for: "\(first)_\(second)") != nil,
                let left = word(first), let right = word(second), min(left.level, right.level) > 0
            else { continue }
            return "\(left.text) \(right.text)"
        }
        return nil
    }

    /// Up to nine words that usually follow, best first.
    ///
    /// - Parameter before: the last one or two words, or one of the signs in the file for a place without a word.
    func followers(of before: [String]) -> [String] {
        let keys = [before.suffix(2).joined(separator: "_"), before.last ?? ""]
        let line = keys.lazy.compactMap { $0.isEmpty ? nil : nextWords.value(for: $0) }.first
        return line?.split(separator: " ").map(String.init) ?? []
    }
}

/// One line of the word list, still as bytes.
private struct Entry {
    let key: UnsafeRawBufferPointer.SubSequence
    let level: Int
    private let line: UnsafeRawBufferPointer.SubSequence

    init?(_ line: UnsafeRawBufferPointer.SubSequence) {
        guard let space = line.firstIndex(of: SortedLines.space) else { return nil }
        key = line[..<space]
        self.line = line
        var level = 0
        for byte in line[(space + 1)...] {
            guard byte != SortedLines.space else { break }
            level = level * 10 + Int(byte) - Int(UInt8(ascii: "0"))
        }
        self.level = level
    }

    var word: Vocabulary.Word {
        let parts = String(decoding: line, as: UTF8.self).split(separator: " ")
        return Vocabulary.Word(text: String(parts.count > 2 ? parts[2] : parts[0]), level: level)
    }
}

/// How far a typed word is from a word that exists. A cost of ten makes a word half as likely.
struct Typo {
    // Small mistakes of a thumb cost less than others.
    private static let swapped = 55
    private static let neighbour = 60
    private static let vowel = 65
    private static let otherLetter = 85
    private static let doubled = 55
    private static let missingOrExtra = 68
    private static let apostrophe = 10
    /// People rarely miss the first letter.
    private static let firstLetter = 25

    private let typed: [UInt8]
    private let letters: UInt32
    /// One mistake in a short word, and two in a long one.
    private let most: Int
    private let mostMistakes: Int

    init(_ typed: String) {
        self.typed = Array(typed.utf8)
        letters = Self.letters(in: self.typed)
        mostMistakes = self.typed.count < 6 ? 1 : 2
        most = self.typed.count < 6 ? 95 : 140
    }

    /// Whether one small mistake of a thumb lies between the two.
    func isOneSlip(from word: some RandomAccessCollection<UInt8>) -> Bool {
        cost(of: word).map { $0 <= Self.missingOrExtra } ?? false
    }

    /// Nil if the word is too far away to be meant.
    func cost(of word: some RandomAccessCollection<UInt8>) -> Int? {
        // An apostrophe is no real mistake.
        guard abs(word.count - typed.count) <= mostMistakes + 1 else { return nil }
        // Every mistake changes at most two letters. This rules out most words with one operation.
        guard (Self.letters(in: word) ^ letters).nonzeroBitCount <= 2 * mostMistakes else { return nil }
        let word = Array(word)
        var previous: [Int] = []
        var row = Array(repeating: 0, count: word.count + 1)
        for column in word.indices {
            row[column + 1] = row[column] + missing(column, in: word, afterTyped: 0)
        }
        for i in typed.indices {
            var next = Array(repeating: 0, count: word.count + 1)
            next[0] = row[0] + extra(i)
            for j in word.indices {
                var cost = row[j] + replaced(typed[i], by: word[j], isFirst: i == 0 && j == 0)
                cost = min(cost, row[j + 1] + extra(i))
                cost = min(cost, next[j] + missing(j, in: word, afterTyped: i + 1))
                if i > 0, j > 0, typed[i] == word[j - 1], typed[i - 1] == word[j], typed[i] != typed[i - 1] {
                    cost = min(cost, previous[j - 1] + Self.swapped)
                }
                next[j + 1] = cost
            }
            guard next.contains(where: { $0 <= most }) else { return nil }
            (previous, row) = (row, next)
        }
        return row[word.count] <= most ? row[word.count] : nil
    }

    private func replaced(_ typed: UInt8, by meant: UInt8, isFirst: Bool) -> Int {
        guard typed != meant else { return 0 }
        let cost =
            if Self.areNeighbours(typed, meant) {
                Self.neighbour
            } else if Self.vowels.contains(typed), Self.vowels.contains(meant) {
                Self.vowel
            } else {
                Self.otherLetter
            }
        return cost + (isFirst ? Self.firstLetter : 0)
    }

    /// The word has this letter, and the typed one does not.
    private func missing(_ index: Int, in word: [UInt8], afterTyped count: Int) -> Int {
        if word[index] == UInt8(ascii: "'") { return Self.apostrophe }
        if index > 0, word[index - 1] == word[index] { return Self.doubled }
        return Self.missingOrExtra + (count == 0 ? Self.firstLetter : 0)
    }

    private func extra(_ index: Int) -> Int {
        if index > 0, typed[index - 1] == typed[index] { return Self.doubled }
        return Self.missingOrExtra + (index == 0 ? Self.firstLetter : 0)
    }

    private static let vowels = Array("aeiou".utf8)
    private static let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"].map { Array($0.utf8) }

    /// How far to the right each row starts, in halves of a key.
    private static let indents = [0, 1, 3]

    /// Whether the two keys touch.
    private static func areNeighbours(_ a: UInt8, _ b: UInt8) -> Bool {
        guard let first = place(of: a), let second = place(of: b) else { return false }
        let distance = 2 * first.column + indents[first.row] - 2 * second.column - indents[second.row]
        return abs(first.row - second.row) <= 1 && abs(distance) <= 2
    }

    private static func place(of letter: UInt8) -> (row: Int, column: Int)? {
        for (row, keys) in rows.enumerated() {
            if let column = keys.firstIndex(of: letter) { return (row, column) }
        }
        return nil
    }

    /// One bit for each letter that occurs. Apostrophes do not count.
    private static func letters(in word: some Sequence<UInt8>) -> UInt32 {
        word.reduce(0) { bits, byte in
            byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "z")
                ? bits | 1 << (byte - UInt8(ascii: "a")) : bits
        }
    }
}
