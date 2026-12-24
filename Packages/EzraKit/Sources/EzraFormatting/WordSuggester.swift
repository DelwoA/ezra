import Foundation

/// What iOS knows about words. The keyboard asks its spelling checker, and the tests answer themselves.
///
/// Each question may take a while, so `WordSuggester` asks only what its own list cannot say.
public protocol SpellingChecker: Sendable {
    /// Nil if it gives no answer now, because it rests after a slow one.
    func isWord(_ word: String) async -> Bool?
    /// In no useful order: iOS returns them by the alphabet, whatever its documentation says.
    func completions(of word: String) async -> [String]
    func guesses(for word: String) async -> [String]
}

/// Names from the user's contacts and their text replacements, as iOS hands them to every keyboard.
public struct PersonalWords: Sendable {
    /// Enough for a large address book, and a bound for the memory.
    static let most = 4_000

    private let words: [(key: String, text: String)]

    /// - Parameter entries: what is typed, and what it stands for.
    public init(_ entries: [(typed: String, text: String)] = []) {
        words = entries.prefix(Self.most).compactMap { typed, text in
            typed.isEmpty || text.isEmpty || typed.contains(where: \.isWhitespace)
                ? nil : (WordContext.key(typed), text)
        }
    }

    func text(for key: String) -> String? { words.first { $0.key == key }?.text }

    func completions(of key: String) -> [String] {
        words.filter { $0.key != key && $0.key.hasPrefix(key) }.map(\.text).sorted { $0.count < $1.count }
    }
}

/// Decides which three words stand above the keys.
public struct WordSuggester: Sendable {
    private let vocabulary: Vocabulary
    public var personal = PersonalWords()

    public init(vocabulary: Vocabulary) {
        self.vocabulary = vocabulary
    }

    private struct Candidate {
        let text: String
        var kind = SuggestedWord.Kind.word
        /// Like the level of a word: ten more is twice as likely.
        let score: Int
    }

    // Scores for what the list of words cannot tell.
    /// The word that most often follows the one in front of it. The second gets less, and so on.
    private static let expected = 60
    private static let expectedStep = 5
    /// There, a rare word is as likely as a common one: "good n" is "night" and not "not".
    private static let leastExpected = 140
    /// Only the capital or the apostrophe is missing.
    private static let sameLetters = 100
    /// The user made this text replacement.
    private static let replacement = 400
    private static let name = 100
    private static let twoWords = 90
    /// Rarer than every word of the list, and in the order of `SpellingChecker`.
    private static let fromChecker = 20
    /// "its" is a word, but "it's" is at least three times as common, and so on.
    private static let apostropheLead = 15
    /// A word that has a common completion is not finished yet, and no mistake.
    private static let commonCompletion = 90
    /// How much rarer than the finished word a longer one may be, in the middle and on the right.
    private static let rarestBest = 50
    private static let rarestOther = 40

    /// Runs away from the main thread, apart from what the checker does.
    @concurrent
    public func suggestions(
        for context: WordContext, asking checker: some SpellingChecker
    ) async -> Suggestions {
        guard !context.typed.isEmpty else {
            return Suggestions(words: Array(next(after: context.before, in: context).prefix(3)))
        }
        let key = context.typedKey
        let own = vocabulary.word(key)
        var candidates = ownCandidates(for: key, own: own, in: context)
        let isKnown: Bool?
        if let text = own?.text ?? personal.text(for: key) {
            // "monday" is not how it is written, and "MONDAY" is.
            isKnown = [text, context.written(text), text.uppercased()].contains(context.typed)
        } else if key.count == 1 {
            isKnown = false
        } else {
            isKnown = await checker.isWord(context.typed)
            candidates += await otherCandidates(
                for: key, isKnown: isKnown, found: candidates, asking: checker)
        }

        var seen: Set<String> = [context.typed]
        candidates = candidates.sorted { $0.score > $1.score }.filter {
            seen.insert(context.written($0.text)).inserted
        }
        // After a finished word, a rare longer one is less likely than whatever comes next.
        let level = own?.level ?? 0
        let best = candidates.first.flatMap { $0.score >= level - Self.rarestBest ? $0 : nil }
        let others = candidates.dropFirst(best == nil ? 0 : 1).filter { $0.score >= level - Self.rarestOther }
        let typed = SuggestedWord(
            text: context.typed, kind: .typed(isKnown: isKnown), atCursor: context.atCursor)
        func suggested(_ candidate: Candidate) -> SuggestedWord {
            SuggestedWord(
                text: context.written(candidate.text), kind: candidate.kind, atCursor: context.atCursor)
        }
        let words =
            [best].compactMap(\.self).map(suggested) + [typed] + others.map(suggested)
            + next(after: context.before.suffix(1) + [key], in: context, isAfterTyped: true)
        return Suggestions(words: Array(words.prefix(3)))
    }

    /// From the lists alone.
    private func ownCandidates(
        for key: String, own: Vocabulary.Word?, in context: WordContext
    ) -> [Candidate] {
        var candidates = vocabulary.completions(of: key, atMost: 4)
            .map { Candidate(text: $0.text, score: $0.level) }
        for (index, text) in vocabulary.followers(of: context.before).enumerated() {
            let follower = WordContext.key(text)
            guard follower != key, follower.hasPrefix(key), let word = vocabulary.word(follower) else {
                continue
            }
            let score = max(word.level, Self.leastExpected) + Self.expected - index * Self.expectedStep
            candidates.append(Candidate(text: text, score: score))
        }
        // "monday" and "i".
        if let own, own.level > 0, context.written(own.text) != context.typed, own.text != key {
            candidates.append(
                Candidate(text: own.text, kind: .correction, score: own.level + Self.sameLetters))
        }
        if let other = vocabulary.withApostrophe(key), other.level > 0 {
            let isMeant = other.level >= (own?.level ?? 0) + Self.apostropheLead
            candidates.append(
                Candidate(
                    text: other.text, kind: isMeant ? .correction : .word,
                    score: other.level + (isMeant ? Self.sameLetters : 0)))
        }
        // A friend called Will does not change the word "will".
        func isOnlyAName(_ text: String) -> Bool { vocabulary.word(WordContext.key(text)) == nil }
        if let text = personal.text(for: key), text != context.typed, own == nil || isOnlyAName(text) {
            candidates.append(Candidate(text: text, score: Self.replacement))
        }
        // One letter fits half of all names.
        if key.count > 1 {
            candidates += personal.completions(of: key).lazy.filter(isOnlyAName).prefix(2).map {
                Candidate(text: $0, score: Self.name)
            }
        }
        return candidates
    }

    /// For letters that are not in the list. Asks no more than it needs.
    ///
    /// - Parameter isKnown: nil if nobody could say. It may be a name then, so nothing is corrected.
    private func otherCandidates(
        for key: String, isKnown: Bool?, found: [Candidate], asking checker: some SpellingChecker
    ) async -> [Candidate] {
        guard key.count > 2 else { return [] }
        var candidates: [Candidate] = []
        let best = found.map(\.score).max() ?? 0
        if isKnown == false, best < Self.commonCompletion {
            candidates = vocabulary.corrections(of: key, atMost: 2)
                .map { Candidate(text: $0.text, kind: .correction, score: $0.level) }
            if let words = vocabulary.withSpace(key) {
                candidates.append(Candidate(text: words, kind: .correction, score: Self.twoWords))
            }
        }
        if best < Self.commonCompletion, found.count + candidates.count < 2 {
            // The shortest first, because it is the one that the others were made from.
            let longer = await checker.completions(of: key).filter(isOffered).sorted { $0.count < $1.count }
            candidates += longer.prefix(2).enumerated()
                .map { Candidate(text: $1, score: Self.fromChecker - $0) }
        }
        if isKnown == false, found.isEmpty, candidates.isEmpty {
            candidates += await checker.guesses(for: key).filter(isOffered).prefix(2).enumerated()
                .map { Candidate(text: $1, kind: .correction, score: Self.fromChecker - $0) }
        }
        return candidates
    }

    /// False for a word that the list has only so that it is not called wrong.
    private func isOffered(_ word: String) -> Bool { vocabulary.word(WordContext.key(word))?.level != 0 }

    /// Always three, so that no place is empty.
    private func next(
        after before: [String], in context: WordContext, isAfterTyped: Bool = false
    ) -> [SuggestedWord] {
        var seen: Set<String> = []
        let words = vocabulary.followers(of: before) + vocabulary.followers(of: [WordContext.anywhere])
        return words.filter { seen.insert($0).inserted }.map {
            // A capital belongs to the word that is being typed, and not to the one after it.
            SuggestedWord(
                text: isAfterTyped && !context.isAllCapitals ? $0 : context.written($0), kind: .next,
                atCursor: context.atCursor)
        }
    }
}
