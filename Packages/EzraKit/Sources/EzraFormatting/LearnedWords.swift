import Foundation

/// What was learned, as an answer to "which word comes now?".
///
/// Nothing is prepared for it: the tables are small, and each finished word changes them. The two sides differ only in
/// who counted.
extension Memory {
    /// A dictated word counts as much as a typed one.
    static let spokenWeight = 1.0
    /// The share that what was learned has at most in a decision. The rest belongs to the word list.
    static let mostShare = 0.5
    /// After so many words it has half of that.
    static let halfShareAt = 400.0
    /// What usually follows the last word says more than how often a word is used.
    static let pairShare = 0.75
    /// Two uses are no rule yet.
    private static let doubt = 1.0
    /// The level of a word that the user would write all the time. See `Vocabulary.Word`. Tried out with the mails of 44
    /// people: if it is lower, the common words of the list hide his own.
    static let topLevel = 262.0

    /// How much what was learned counts beside the word list, from 0 to 1.
    var share: Double {
        let words = Double(typed.finished) + Self.spokenWeight * Double(spoken.finished)
        return Self.mostShare * words / (words + Self.halfShareAt)
    }

    /// How likely each word is that starts like this, as far as the user's own words say it.
    ///
    /// - Parameters:
    ///   - prefix: empty before the first letter. Then only words count that have followed the last one before.
    ///   - previous: the last word of the same sentence.
    func likelihoods(of prefix: String, after previous: String?, with vocabulary: Vocabulary) -> [String:
        Double]
    {
        var likelihoods: [String: Double] = [:]
        if !prefix.isEmpty {
            let all =
                typed.words.values.reduce(0) { $0 + typed.worth($1.use) }
                + spoken.words.values.reduce(0) { $0 + Self.spokenWeight * spoken.worth($1.use) }
            for (key, worth) in worths(of: \.words, startingWith: prefix) {
                likelihoods[key] = (1 - Self.pairShare) * worth / all
            }
        }
        if let previous {
            for (key, share) in followers(of: previous) where key.utf8.starts(with: prefix.utf8) {
                likelihoods[key, default: 0] += Self.pairShare * share
            }
        }
        return likelihoods.filter { isOffered($0.key, with: vocabulary) && !yours.hides($0.key) }
    }

    /// In how many cases each word came after this one.
    private func followers(of first: String) -> [String: Double] {
        let start = first + " "
        let followers = worths(of: \.pairs, startingWith: start).filter { !yours.hides($0.key) }
        // There were also words that came only once behind it.
        let alone = typed.words[first].map { typed.worth($0.use) } ?? 0
        let said = spoken.words[first].map { spoken.worth($0.use) } ?? 0
        let all = max(followers.values.reduce(0, +), alone + Self.spokenWeight * said) + Self.doubt
        return Dictionary(
            uniqueKeysWithValues: followers.map { (String($0.key.dropFirst(start.count)), $0.value / all) })
    }

    /// The words that the user writes most, for a place where nothing else is known.
    func favourites(_ count: Int, with vocabulary: Vocabulary) -> [String] {
        worths(of: \.words)
            .filter { isOffered($0.key, with: vocabulary) && !yours.hides($0.key) }
            .sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(count).map(\.key)
    }

    /// What the entries that start like this are worth on both sides together, under the spelling that the user wants.
    private func worths<Value: Counted>(
        of table: (MemoryCounts) -> WordTable<Value>, startingWith start: String = ""
    ) -> [String: Double] {
        var worths: [String: Double] = [:]
        for (counts, weight) in [(typed, 1), (spoken, Self.spokenWeight)] {
            for (key, value) in entries(of: table(counts), startingWith: start) {
                worths[key, default: 0] += weight * counts.worth(value.use)
            }
        }
        return worths
    }

    // MARK: Phrases

    /// The rest of a phrase that the user has begun, if it comes in at least half of the cases. The longest one.
    ///
    /// - Parameters:
    ///   - words: the last words of the sentence that belong together, without the one that is being typed.
    ///   - letters: of the word that is being typed. The rest has to go on with them.
    func rest(ofPhraseAfter words: [String], letters: String = "", with vocabulary: Vocabulary) -> String? {
        for length in stride(from: words.count, to: 0, by: -1) {
            let start = words.suffix(length).joined(separator: " ")
            let begun = start + " " + letters
            let own = yours.entries(after: begun)
            if let entry = own.first(where: \.isPinned) ?? own.last {
                return entry.text.split(separator: " ").dropFirst(length).joined(separator: " ")
            }
            // Of what was counted, one word is no beginning.
            guard length > 1 else { return nil }
            let cases = uses(of: length == 2 ? \.pairs : \.phrases, startingWith: start)[start] ?? Uses()
            let longest = uses(of: \.phrases, startingWith: begun).filter { key, uses in
                key != begun && uses.all >= MemoryItem.leastUses && 2 * uses.all >= cases.all
                    && !yours.hides(key)
            }.max { ($0.key.count, $0.value.all, $0.key) < ($1.key.count, $1.value.all, $1.key) }
            let rest = longest.map { MemoryKey.words(of: $0.key).dropFirst(length) } ?? []
            if !rest.isEmpty, rest.allSatisfy({ isOffered($0, with: vocabulary) }) {
                return rest.map { written($0, with: vocabulary) }.joined(separator: " ")
            }
        }
        return nil
    }

    // MARK: Emoji

    /// The emoji that the user has added for a word or a name, or kept for it. The last one first.
    func addedEmoji(for name: String) -> [String] {
        let key = MemoryKey.key(name)
        let entries = yours.entries.reversed().filter { $0.emoji != nil && $0.key == key }
        return (entries.filter(\.isPinned) + entries.filter { !$0.isPinned }).compactMap(\.emoji)
    }

    /// How often he took it from the bar for these words.
    func uses(of emoji: String, for name: String) -> Int {
        typed.emoji["\(emoji) \(MemoryKey.key(name))"]?.uses ?? 0
    }
}
