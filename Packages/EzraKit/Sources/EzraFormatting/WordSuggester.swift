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
    /// The text replacements: what is typed and what is written differ in more than their capitals. "will" and "Will" is
    /// a friend, and must not change the word.
    private let replacements: [String: (typed: String, text: String)]

    /// - Parameter entries: what is typed, and what it stands for.
    public init(_ entries: [(typed: String, text: String)] = []) {
        let usable = entries.lazy.filter { typed, text in
            !typed.isEmpty && !text.isEmpty && !typed.contains(where: \.isWhitespace)
        }.map { (key: WordContext.key($0.typed), entry: $0) }
        words = usable.prefix(Self.most).map { ($0.key, $0.entry.text) }
        // From all entries, so that a large address book does not push them out.
        replacements = Dictionary(
            usable.filter { $0.key != WordContext.key($0.entry.text) }.prefix(Self.most).map {
                ($0.key, $0.entry)
            },
            uniquingKeysWith: { first, _ in first })
    }

    func text(for key: String) -> String? { replacements[key]?.text ?? words.first { $0.key == key }?.text }

    func isReplacement(_ key: String) -> Bool { replacements[key] != nil }

    /// The long text for a finished abbreviation. In capitals, it stays as it was typed, unless it is written that way.
    ///
    /// - Parameter startsWithCapital: shift was on by itself for its first letter.
    fileprivate func automaticText(for typed: String, startsWithCapital: Bool) -> String? {
        guard let entry = replacements[WordContext.key(typed)] else { return nil }
        if typed.withStraightApostrophes == entry.typed.withStraightApostrophes || typed == typed.lowercased()
        {
            return entry.text
        }
        guard startsWithCapital, typed.dropFirst() == typed.dropFirst().lowercased() else { return nil }
        return InsertionSpacing.capitalizingSentenceStart(entry.text, before: nil)
    }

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
        /// The next space writes it by itself.
        var isAutomatic = false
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
    ///
    /// - Parameter isQuiet: the user writes another language. See `OtherLanguage`.
    @concurrent
    public func suggestions(
        for context: WordContext, isQuiet: Bool = false, asking checker: some SpellingChecker
    ) async -> Suggestions {
        guard !context.typed.isEmpty else {
            let words = isQuiet ? [] : next(after: context.before, in: context)
            return Suggestions(words: Array(words.prefix(3)))
        }
        let key = context.typedKey
        let own = vocabulary.word(key)
        var candidates = ownCandidates(for: key, own: own, in: context)
        let isKnown: Bool?
        if let text = own?.text ?? personal.text(for: key) {
            // "monday" is not how it is written, and "MONDAY" is.
            isKnown = [text, context.written(text), text.uppercased()].contains(where: context.isTyped)
        } else if key.count == 1 {
            isKnown = false
        } else {
            isKnown = await checker.isWord(context.typed.withStraightApostrophes)
            candidates += await otherCandidates(
                for: key, isKnown: isKnown, found: candidates, asking: checker)
        }

        var seen: Set<String> = [context.typed.withStraightApostrophes]
        candidates = candidates.sorted { $0.score > $1.score }.filter {
            seen.insert(context.written($0.text).withStraightApostrophes).inserted
        }
        // After a finished word, a rare longer one is less likely than whatever comes next.
        let level = own?.level ?? 0
        let best = candidates.first.flatMap { $0.score >= level - Self.rarestBest ? $0 : nil }
        let others = candidates.dropFirst(best == nil ? 0 : 1).filter { $0.score >= level - Self.rarestOther }
        let typed = SuggestedWord(
            text: context.typed, kind: .typed(isKnown: isKnown), atCursor: context.atCursor)
        func suggested(_ candidate: Candidate) -> SuggestedWord {
            // Nobody can call a word of another language a mistake, so nothing gets the line of a correction.
            SuggestedWord(
                text: context.written(candidate.text), kind: isQuiet ? .word : candidate.kind,
                atCursor: context.atCursor)
        }
        let guesses = others.map(suggested)
        // The first one stands in the middle. In another language, that is what was typed, unless the next space would
        // write something else. English next words say nothing there, so places can stay empty: they are for the
        // words that the keyboard will learn.
        let words =
            switch best {
            case let best? where !isQuiet || best.isAutomatic: [suggested(best), typed] + guesses
            case let best: [typed] + [best].compactMap(\.self).map(suggested) + guesses
            }
        let following =
            isQuiet ? [] : next(after: context.before.suffix(1) + [key], in: context, isAfterTyped: true)
        return Suggestions(words: Array((words + following).prefix(3)))
    }

    /// Whether a finished word belongs to another language: nobody knows it as English. Nil if the checker gives no
    /// answer now. Runs away from the main thread, like the suggestions.
    @concurrent
    public func isStranger(_ word: String, asking checker: some SpellingChecker) async -> Bool? {
        isKnown(word) ? false : await checker.isWord(word.withStraightApostrophes).map(!)
    }

    /// Whether a word is no stranger, as far as this can be said without the checker.
    private func isKnown(_ word: String) -> Bool {
        let key = WordContext.key(word)
        // Other alphabets are typed on other keyboards, and say nothing about these letters.
        guard key.count > 1, key.count <= WordContext.longestWord,
            Self.hasOnlyEnglishLetters(key)
        else { return true }
        func isListed(_ key: String) -> Bool { vocabulary.word(key) != nil || personal.text(for: key) != nil }
        // "dont" only lacks its apostrophe, and "Nethmi's" is the car of somebody in the contacts.
        return isListed(key) || vocabulary.withApostrophe(key) != nil
            || key.hasSuffix("'s") && isListed(String(key.dropLast(2)))
    }

    private static func hasOnlyEnglishLetters(_ key: String) -> Bool {
        key.utf8.allSatisfy { UInt8(ascii: "a")...UInt8(ascii: "z") ~= $0 || $0 == UInt8(ascii: "'") }
    }

    /// What the keyboard writes by itself in place of a word that has just been finished. Asks no checker, because a key
    /// waits for the answer.
    public func automaticText(for word: AutomaticChange.Word, in language: OtherLanguage) -> String? {
        personal.automaticText(for: word.typed, startsWithCapital: word.startsWithCapital)
            ?? capitalI(for: word, in: language)
    }

    /// "I" for "i", also in "i'm".
    private func capitalI(for word: AutomaticChange.Word, in language: OtherLanguage) -> String? {
        guard ["i", "i'm", "i'll", "i've", "i'd"].contains(word.typed.withStraightApostrophes) else {
            return nil
        }
        // "i.e." and the points of a list.
        if word.typed == "i", [".", ")", "]", "}"].contains(word.mark) { return nil }
        // Where shift comes by itself, a small letter means that the user has turned it off.
        // Where nothing says that this is English, as behind "@anna" or "så", it can be a word of another language.
        let before = WordContext.lastWords(of: word.front)
        guard word.capitals != .none, !word.startsWithCapital, !before.isEmpty,
            before.allSatisfy({ Self.hasOnlyEnglishLetters(WordContext.key($0)) }),
            language.isSurelyEnglish(before, isKnown: isKnown)
        else { return nil }
        return "I" + word.typed.dropFirst()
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
        if let own, own.level > 0, !context.isTyped(context.written(own.text)), own.text != key {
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
        let isReplacement = personal.isReplacement(key)
        if let text = personal.text(for: key), !context.isTyped(text),
            own == nil || isReplacement || isOnlyAName(text)
        {
            candidates.append(
                Candidate(
                    text: text, score: Self.replacement,
                    isAutomatic: personal.automaticText(
                        for: context.typed, startsWithCapital: context.startsWithCapital) != nil)
            )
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
