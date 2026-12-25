import Foundation

/// Decides what a finished word changes in the counts. One for each process, because what was used only once and is more
/// than a word leaves no trace outside of its memory.
///
/// Whoever has the files must not be able to put a message together from them. So a word is only written down openly
/// when it is used again, and that at least 30 words later: a password that is typed twice to confirm it does not count.
/// Two words together have to come again while this process lives. And a phrase grows from what can be read already.
struct MemoryLearner: Sendable {
    static let leastDistance = 30
    /// How often two words have to come before it is noted how they go on. With 2, somebody who has the file and tries
    /// every word could put half as many sentences more together.
    static let leastBeginning = 3
    /// After so many words, a pair that came once counts as never seen. Otherwise the pairs that can be read would grow for
    /// as long as this process lives, and with them the sentences that somebody could put together.
    static let pairLifetime = 500

    /// Only for the codes in here.
    private let salt = MemoryKey.newSalt()
    /// How many words this process has seen.
    private var position = 0
    /// Where single words came first and phrases were counted last, as far as that is less than 30 words ago.
    private var lately: [UInt64: Int] = [:]
    /// Where each pair came first, as far as that still counts.
    private var pairs: [UInt64: Int] = [:]
    /// The last words of this sentence that belong together, at most four.
    private var before: [String] = []

    /// The next word belongs to another text.
    mutating func endText() { before = [] }

    /// Counts a word.
    ///
    /// - Returns: what has changed, for the file.
    mutating func learn(
        _ word: FinishedWord, in counts: inout MemoryCounts, yours: YourWords, vocabulary: Vocabulary
    ) -> [MemoryCounts.Change] {
        let key = MemoryKey.key(word.text)
        position += 1
        let known = vocabulary.word(key)
        var changes = [
            MemoryCounts.Change.finished(
                isUnknown: known == nil && vocabulary.withApostrophe(key) == nil && !MemoryKey.isLetter(key),
                wasOffered: word.wasOffered)
        ]
        counts.apply(changes[0])
        func count(_ change: MemoryCounts.Change?) {
            guard let change else { return }
            counts.apply(change)
            changes.append(change)
        }

        let isLetter = MemoryKey.isLetter(key)
        // A word that is never offered is not learned either.
        guard isLetter || MemoryKey.isWord(key), known?.level != 0, !yours.hides(key) else {
            before = []
            return changes
        }
        if !isLetter { count(use(of: key, by: word, in: counts)) }

        // Letters in a row spell something.
        let isJoined = word.isJoined && !(isLetter && before.last.map(MemoryKey.isLetter) == true)
        before = (isJoined ? before : []).suffix(MemoryKey.wordsInPhrase.upperBound - 1) + [key]
        for length in 2...MemoryKey.wordsInPhrase.upperBound where length <= before.count {
            let words = before.suffix(length)
            let text = words.joined(separator: " ")
            guard !yours.hides(text) else { continue }
            if length == 2 {
                count(use(ofPair: text, in: counts))
            } else if counts.canRead(words) {
                count(use(ofPhrase: text, from: words.dropLast(), in: counts))
            }
        }
        return changes
    }

    /// Counts an emoji that the user has taken for a word. As with a word, the first time leaves only a mark.
    mutating func learn(emoji: String, for name: String, in counts: inout MemoryCounts, yours: YourWords)
        -> [MemoryCounts.Change]
    {
        let words = MemoryKey.words(of: MemoryKey.key(name))
        let key = ([emoji] + words).joined(separator: " ")
        guard MemoryCounts.wordsForEmoji ~= words.count, !yours.hides(key),
            words.allSatisfy({ MemoryKey.isWord($0) || MemoryKey.isLetter($0) })
        else { return [] }
        let isKnown = counts.emoji[key] != nil || counts.wordCodes[counts.code(key)] != nil
        let change = isKnown ? MemoryCounts.Change.emoji(key) : .wordOnce(key)
        counts.apply(change)
        return [change]
    }

    private mutating func use(of key: String, by word: FinishedWord, in counts: MemoryCounts)
        -> MemoryCounts.Change?
    {
        let again = MemoryCounts.Change.word(
            key, written: word.startsSentence ? nil : word.text.withStraightApostrophes,
            isChosen: word.isChosen)
        if counts.words[key] != nil { return again }
        let last = counts.wordCodes[counts.code(key)]
        guard let last else {
            remember(key)
            return .wordOnce(key)
        }
        return isLongAgo(key, last: last, in: counts) ? again : nil
    }

    private mutating func use(ofPair key: String, in counts: MemoryCounts) -> MemoryCounts.Change? {
        if counts.pairs[key] != nil { return .pair(key) }
        let code = MemoryKey.code(key, salt: salt)
        let position = position
        guard let first = pairs[code], position - first <= Self.pairLifetime else {
            // No word begins more than one pair, so at least half of them go.
            if pairs.count >= 2 * Self.pairLifetime {
                pairs = pairs.filter { position - $0.value <= Self.pairLifetime }
            }
            pairs[code] = position
            return nil
        }
        guard position - first >= Self.leastDistance, counts.canRead(MemoryKey.words(of: key)) else {
            return nil
        }
        pairs[code] = nil
        return .pair(key)
    }

    /// - Parameter beginning: the phrase without its last word.
    private mutating func use(
        ofPhrase key: String, from beginning: ArraySlice<String>, in counts: MemoryCounts
    ) -> MemoryCounts.Change? {
        let start = beginning.joined(separator: " ")
        guard counts.phrases[start] != nil || (counts.pairs[start]?.uses ?? 0) >= Self.leastBeginning else {
            return nil
        }
        let last = counts.phrases[key]?.last ?? counts.phraseCodes[counts.code(key)]
        // Every use of a phrase has to stand alone, and not only the second.
        if let last, !isLongAgo(key, last: last, in: counts) { return nil }
        remember(key)
        return last == nil ? .phraseOnce(key) : .phrase(key)
    }

    private mutating func remember(_ key: String) {
        if lately.count >= 8 * Self.leastDistance {
            let position = position
            lately = lately.filter { position - $0.value < Self.leastDistance }
        }
        lately[MemoryKey.code(key, salt: salt)] = position
    }

    /// Whether at least 30 words lie between the last use and this one. Another process may have seen that one, and then
    /// the file only says in which thousand it was.
    private func isLongAgo(_ key: String, last thousand: Int, in counts: MemoryCounts) -> Bool {
        if let place = lately[MemoryKey.code(key, salt: salt)] {
            return position - place >= Self.leastDistance
        }
        let latest = 1000 * (thousand + 1) - 1
        return position > Self.leastDistance || counts.finished - latest >= Self.leastDistance
    }
}

/// Learns from the dictations that were delivered. Keep one for as long as the process lives: a pair of words has to come
/// twice before it is written down, and only this knows of the first time.
public struct DictationLearner: Sendable {
    private var learner = MemoryLearner()

    public init() {}

    /// Counts the words of a text.
    ///
    /// - Parameter memory: made from the files as they are now.
    /// - Returns: what has to be in `spoken.txt` from now on. Nil if the text teaches nothing. The text itself is not kept.
    public mutating func learn(_ text: String, in memory: Memory, with vocabulary: Vocabulary) -> Data? {
        let words = FinishedWord.words(in: text)
        // One word alone can be a password, as with the keys.
        guard words.count > 1 else { return nil }
        var counts = memory.spoken
        let before = counts
        learner.endText()
        for word in words {
            _ = learner.learn(word, in: &counts, yours: memory.yours, vocabulary: vocabulary)
        }
        learner.endText()
        guard counts != before else { return nil }
        return counts.saved(after: before.thousand, yours: memory.yours, vocabulary: vocabulary)
    }
}

extension MemoryCounts {
    /// The file with what was counted. Tidies it once for each thousand words.
    ///
    /// - Parameter old: the thousand that the file had before.
    mutating func saved(after old: Int, yours: YourWords, vocabulary: Vocabulary) -> Data {
        if yours.hasForgotten { drop(where: yours.hides) }
        if thousand > old {
            tidy { vocabulary.word($0) != nil || yours.contains($0) }
        }
        return data()
    }
}
