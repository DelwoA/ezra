import Foundation
import Testing

@testable import EzraFormatting

/// Somebody has `typed.txt`, sees the pairs and phrases in it, and tries every word behind the beginning of a phrase
/// against the marks. How many whole sentences can he put together?
@Suite struct MemoryLeakTests {
    /// Of 524 real sentences, 15 at most is the limit of the plan. Catches pairs that count for as long as the keyboard's
    /// process lives, and phrases that begin with what came only twice.
    @Test func hardlyAnySentenceCanBePutTogether() async throws {
        let read = await withTaskGroup(of: (Int, Int).self) { group in
            for number in 1...3 { group.addTask { Self.readable(of: number) } }
            return await group.reduce((0, 0)) { ($0.0 + $1.0, $0.1 + $1.1) }
        }
        #expect(524 * read.0 <= 15 * read.1, "\(read.0) of \(read.1)")
    }

    /// Of the last 200 sentences, after ten thousand words in one process.
    private static func readable(of number: Int) -> (Int, of: Int) {
        var person = Person(number)
        var learner = MemoryLearner()
        var counts = MemoryCounts()
        let yours = YourWords()
        var sentences: [[String]] = []
        while counts.finished < 10_000 {
            sentences.append(person.sentence())
            let thousand = counts.thousand
            for word in FinishedWord.words(in: sentences[sentences.count - 1].joined(separator: " ")) {
                _ = learner.learn(word, in: &counts, yours: yours, vocabulary: vocabulary)
            }
            learner.endText()
            if counts.thousand > thousand { counts.tidy { _ in false } }
        }
        return (sentences.suffix(200).count { canBeRead($0, in: counts) }, 200)
    }

    /// Whether each word follows from the ones before it.
    private static func canBeRead(_ words: [String], in counts: MemoryCounts) -> Bool {
        func text(_ range: Range<Int>) -> String { words[range].joined(separator: " ") }
        return (1..<words.count).allSatisfy { index in
            if counts.pairs[text((index - 1)..<(index + 1))] != nil { return true }
            return MemoryKey.wordsInPhrase.contains { length in
                (max(0, index - length + 1)..<index).contains { start in
                    let end = start + length
                    guard end <= words.count else { return false }
                    if counts.phrases[text(start..<end)] != nil { return true }
                    // The mark of a phrase says that it ends with this word, if its beginning can be read.
                    let beginning = text(start..<(end - 1))
                    return end - 1 == index
                        && (counts.pairs[beginning] != nil || counts.phrases[beginning] != nil)
                        && counts.phraseCodes[counts.code(text(start..<end))] != nil
                }
            }
        }
    }

    /// Writes in a made-up language: a few words come often, and each likes some others behind it.
    private struct Person {
        /// The same numbers in each run.
        private var state: UInt64
        private static let words = 800

        init(_ number: Int) { state = UInt64(number) &* 0x9e37_79b9_7f4a_7c15 }

        private mutating func random() -> Double {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return Double(state >> 11) / Double(1 << 53)
        }

        /// The first ones come most, as in every language.
        private mutating func rank(of count: Int) -> Int {
            min(count, Int(exp2(random() * log2(Double(count + 1))))) - 1
        }

        private static func text(_ word: Int) -> String {
            let (first, second) = (Array("bdgklmnprstvz"), Array("aeiou"))
            var (rest, text) = (word + 70, "")
            while rest > 0 {
                text += "\(first[rest % 13])\(second[rest / 13 % 5])"
                rest /= 65
            }
            return "x" + text
        }

        mutating func sentence() -> [String] {
            var words = [rank(of: Self.words)]
            for _ in 0..<(4 + rank(of: 9)) {
                let last = words[words.count - 1]
                words.append(
                    random() < 0.45 ? (last * 31 + 7 * rank(of: 20)) % Self.words : rank(of: Self.words))
            }
            return words.map(Self.text)
        }
    }
}
