import Foundation

/// How a word or a phrase is written down when it is counted, and what may be counted at all.
enum MemoryKey {
    static let longestWord = WordContext.longestWord
    static let wordsInPhrase = 3...5

    /// In small letters, with straight apostrophes. The spelling is never changed: "kohomada" and "kohomda" are two words,
    /// and nobody could say which one is right.
    static func key(_ text: some StringProtocol) -> String {
        WordContext.key(text).precomposedStringWithCanonicalMapping
    }

    /// Letters and apostrophes only, so no number and no address. "sooo" is none, because it has no spelling.
    static func isWord(_ key: some StringProtocol) -> Bool {
        // A full file has thousands, and most need no look at what Unicode says about a letter.
        if let isWord = isEnglishWord(key.utf8) { return isWord }
        guard 2...longestWord ~= key.count else { return false }
        var run = 0
        var last: Character?
        for character in key {
            guard WordContext.isInWord(character) else { return false }
            run = character == last ? run + 1 : 1
            guard run < 3 else { return false }
            last = character
        }
        return true
    }

    /// The same for a file that was written by this app, where `isWord` was asked before. In other alphabets, that takes
    /// longer than all the rest of reading, so here every letter that is not plain English counts as one.
    static func mayBeWord(_ letters: UnsafeRawBufferPointer) -> Bool {
        if let isWord = isEnglishWord(letters) { return isWord }
        return letters.allSatisfy { $0 >= 0x80 || WordContext.isEnglish($0) }
            // A damaged letter would become another one.
            && String(decoding: letters, as: UTF8.self).utf8.elementsEqual(letters)
    }

    /// Nil if there are other letters, or capitals.
    private static func isEnglishWord(_ letters: some Collection<UInt8>) -> Bool? {
        var run = 0
        var last: UInt8?
        var isWord = true
        for letter in letters {
            guard WordContext.isEnglish(letter) else { return nil }
            run = letter == last ? run + 1 : 1
            if run == 3 { isWord = false }
            last = letter
        }
        return isWord && 2...longestWord ~= letters.count
    }

    static func words(of key: String) -> [String] { key.split(separator: " ").map(String.init) }

    /// "I" and "a" say nothing alone, so they have no count. In a pair or a phrase they are as good as any word.
    static func isLetter(_ key: some StringProtocol) -> Bool { key.count == 1 && key.first?.isLetter == true }

    /// A mark in place of a word, so that a file can say "seen before" without saying what.
    ///
    /// The salt makes the marks of two iPhones differ. It protects nothing from somebody who has the file and tries every
    /// word of a dictionary, and the privacy page says so.
    static func code(_ key: some StringProtocol, salt: UInt64) -> UInt64 {
        var code = Code(salt: salt)
        code.add(key)
        return code.value
    }

    /// The code of a text that is still going on.
    struct Code {
        private var state: UInt64

        init(salt: UInt64) { state = 0xcbf2_9ce4_8422_2325 ^ salt }

        // FNV-1a.
        mutating func add(_ byte: UInt8) { state = (state ^ UInt64(byte)) &* 0x100_0000_01b3 }
        mutating func add(_ text: some StringProtocol) { for byte in text.utf8 { add(byte) } }

        /// With a last step that spreads each letter over all bits.
        var value: UInt64 {
            var code = (state ^ (state >> 30)) &* 0xbf58_476d_1ce4_e5b9
            code = (code ^ (code >> 27)) &* 0x94d0_49bb_1331_11eb
            return code ^ (code >> 31)
        }
    }

    /// Whether one of the texts in this one has such a code. In "let me know", these are "let", "let me", "let me know",
    /// "me", "me know" and "know".
    ///
    /// Makes no strings, because it is asked for each line of a full file.
    ///
    /// - Parameter longest: how many words such a text can have.
    static func hasPart(
        _ key: UnsafeRawBufferPointer, salt: UInt64, longest: Int, where isWanted: (UInt64) -> Bool
    ) -> Bool {
        let space = UInt8(ascii: " ")
        for start in key.indices where start == 0 || key[start - 1] == space {
            var code = Code(salt: salt)
            var words = 0
            for place in start..<key.count {
                code.add(key[place])
                guard place + 1 == key.count || key[place + 1] == space else { continue }
                if isWanted(code.value) { return true }
                words += 1
                if words == longest { break }
            }
        }
        return false
    }

    static func newSalt() -> UInt64 { .random(in: 1 ... .max) }
}

/// One word that somebody has typed or said, with what counting has to know about it.
struct FinishedWord: Equatable, Sendable {
    /// As it was written.
    let text: String
    /// It comes right behind the word before it, with one space between them. Only then do the two say something together.
    let isJoined: Bool
    /// Its first letter would be a capital in any case, and says nothing about how the word is written.
    let startsSentence: Bool
    /// The bar had it before it was finished.
    var wasOffered = false
    /// It came from the bar, or the user has kept it there.
    var isChosen = false

    /// All words of a text. Numbers, addresses, tags and "b4" are none.
    static func words(in text: some StringProtocol, startsSentence: Bool = true) -> [FinishedWord] {
        var words: [FinishedWord] = []
        var isAtStart = startsSentence
        // Whether the next word can be joined to the last one.
        var isOpen = false
        var index = text.startIndex
        while index < text.endIndex {
            let start = index
            while index < text.endIndex, !text[index].isWhitespace { index = text.index(after: index) }
            let piece = text[start..<index]
            let found = WordContext.words(in: Substring(piece))
            for (place, word) in found.enumerated() {
                let isFirst = place == 0
                words.append(
                    FinishedWord(
                        text: word, isJoined: isFirst && isOpen && piece.hasPrefix(word),
                        startsSentence: isFirst && isAtStart))
            }
            isOpen = found.last.map { piece.hasSuffix($0) } ?? false
            if !piece.isEmpty { isAtStart = InsertionSpacing.startsSentence(after: String(piece) + " ") }
            // Exactly one space joins.
            let gap = index
            while index < text.endIndex, text[index].isWhitespace {
                if text[index].isNewline { isAtStart = true }
                index = text.index(after: index)
            }
            if text[gap..<index] != " " { isOpen = false }
        }
        return words
    }

    /// Room for four long words, and what comes before them.
    private static let reach = 120

    /// The last words that a phrase can go on with, in small letters. None if the next word does not belong to them.
    static func lastJoined(in text: String) -> [String] {
        guard text.last == " " else { return [] }
        // An "x" shows whether the next word is joined.
        let end = text.suffix(reach)
        var words = words(in: end + "x", startsSentence: false)
        // The first word may have lost its beginning.
        if end.startIndex != text.startIndex { words.removeFirst() }
        var last: [String] = []
        // Each word says whether the one before it belongs to it.
        while words.popLast()?.isJoined == true, let word = words.last,
            last.count < MemoryKey.wordsInPhrase.upperBound - 1
        {
            last.insert(MemoryKey.key(word.text), at: 0)
        }
        return last
    }
}
