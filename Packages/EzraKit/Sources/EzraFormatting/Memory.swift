import Foundation

/// All that was learned: from the keys, from dictations, and what the user has changed about it. Both sides make it from
/// the three files, and add them up only here.
public struct Memory: Sendable {
    /// Of the keyboard. Only it counts here.
    var typed: MemoryCounts
    /// Of the app. Only it counts here.
    var spoken: MemoryCounts
    /// Change this, and the items change with it.
    public var yours: YourWords

    /// - Parameters: what is in the three files. Nil for one that does not exist yet.
    public init(typed: Data? = nil, spoken: Data? = nil, yours: Data? = nil) throws(MemoryError) {
        self.typed = try MemoryCounts(typed)
        self.spoken = try MemoryCounts(spoken)
        self.yours = try YourWords(yours)
    }

    // MARK: Correcting and forgetting

    /// Changes how something is written, and whether it comes first. What was counted for the old spelling counts for the
    /// new one from now on. Nothing disappears that could be seen until then, unless it was forgotten in the new spelling,
    /// and nothing that was forgotten comes back.
    public mutating func save(_ item: MemoryItem, as text: String, isPinned: Bool) throws(YourWords.Problem) {
        var new = yours
        try new.save(item, as: text, isPinned: isPinned)
        // Something with the old spelling can be forgotten, and the same with the new one is not. An emoji has no
        // spellings: it just leaves its old word.
        if item.emoji == nil {
            for key in typed.keys + spoken.keys
            where new.hides(key) && !yours.hides(key) && !new.hasPart(of: key, forgottenIn: yours) {
                new.show(key)
            }
        }
        yours = new
    }

    /// What `spoken.txt` has to hold once the words that the user wants forgotten are gone from it. Nil if none of them is
    /// in it. For `MemoryHost.removeForgotten`.
    public static func spokenWithoutForgotten(_ spoken: Data?, yours: Data?) throws(MemoryError) -> Data? {
        let memory = try Memory(spoken: spoken, yours: yours)
        guard memory.spoken.has(where: memory.yours.hides) else { return nil }
        var counts = memory.spoken
        counts.drop(where: memory.yours.hides)
        return counts.data()
    }

    // MARK: Numbers

    public var typedWords: Int { typed.finished }
    public var spokenWords: Int { spoken.finished }
    /// How many of all of them no English list knows.
    public var unknownWords: Int { typed.unknown + spoken.unknown }
    /// For each thousand typed words, how many were in the bar before they were finished. Oldest first, at most 20, and
    /// only full thousands.
    public var offeredByThousand: [Int] { Array(typed.offered.dropLast()) }

    // MARK: Items

    /// Everything that was learned or added, most used first. Takes a while with full files, so call it away from the
    /// main thread.
    public func items(with vocabulary: Vocabulary) -> [MemoryItem] {
        var words = uses(of: \.words)
        var pairs = uses(of: \.pairs)
        var phrases = uses(of: \.phrases)
        let emoji = uses(of: \.emoji)
        // A word that was corrected into two is the same as the two, if they were written too.
        words.merge(from: &pairs, isInItself: yours.isInItself)
        words.merge(from: &phrases, isInItself: yours.isInItself)
        pairs.merge(from: &phrases, isInItself: yours.isInItself)
        let longest = Self.longestUses(of: phrases)

        var items: [MemoryItem] = []
        func add(_ name: String, kind: MemoryItem.Kind, uses: Uses, isShown: Bool, isOffered: Bool) {
            let entry = yours.entry(name)
            let sign = kind == .emoji ? name.prefix { $0 != " " } : ""
            let key = sign.isEmpty ? name : String(name.dropFirst(sign.count + 1))
            items.append(
                MemoryItem(
                    kind: kind, text: entry?.text ?? written(key, with: vocabulary),
                    emoji: sign.isEmpty ? nil : String(sign), was: entry?.was ?? [], typed: uses.typed,
                    spoken: uses.spoken,
                    isPinned: entry?.isPinned == true, isAddedByUser: entry?.isAddedByUser == true,
                    isShown: entry != nil || isShown && isOffered, isOffered: entry != nil || isOffered,
                    isQuestion: entry == nil && kind == .word && !isOffered
                        && uses.spoken >= MemoryItem.leastUses))
        }
        for (key, uses) in words {
            let word = vocabulary.word(key)
            let isOrdinary = word.map { written(key, with: vocabulary) == $0.text } ?? false
            add(
                key, kind: .word, uses: uses, isShown: !isOrdinary && vocabulary.withApostrophe(key) == nil,
                isOffered: isOffered(key, with: vocabulary))
        }
        for (key, uses) in pairs {
            add(
                key, kind: yours.entry(key)?.isAddedByUser == true ? .phrase : .next, uses: uses,
                // What is simply English is in the list that everybody has.
                isShown: uses.all >= MemoryItem.leastUses
                    && MemoryKey.words(of: key).contains {
                        !MemoryKey.isLetter($0) && vocabulary.word($0) == nil
                    },
                isOffered: isOffered(key, with: vocabulary))
        }
        for (key, uses) in phrases {
            let isPart = Double(longest[key] ?? 0) >= MemoryItem.mostlyPart * Double(uses.all)
            add(
                key, kind: .phrase, uses: uses, isShown: uses.all >= MemoryItem.leastUses && !isPart,
                isOffered: isOffered(key, with: vocabulary))
        }
        for (key, uses) in emoji { add(key, kind: .emoji, uses: uses, isShown: true, isOffered: true) }
        // What the user has added and nobody has used yet.
        for entry in yours.entries {
            let name = entry.name
            guard words[name] == nil, pairs[name] == nil, phrases[name] == nil, emoji[name] == nil else {
                continue
            }
            let kind: MemoryItem.Kind =
                entry.emoji != nil ? .emoji : entry.key.contains(" ") ? .phrase : .word
            add(name, kind: kind, uses: Uses(), isShown: true, isOffered: true)
        }
        return items.sorted { ($0.typed + $0.spoken, $1.text) > ($1.typed + $1.spoken, $0.text) }
    }

    /// How often something was used, whatever its spelling was then.
    struct Uses: Equatable, Sendable {
        var typed = 0
        var spoken = 0
        var all: Int { typed + spoken }
    }

    func uses<Value: Counted>(
        of table: (MemoryCounts) -> WordTable<Value>, startingWith start: String = ""
    ) -> [String: Uses] {
        var uses: [String: Uses] = [:]
        for (counts, side) in [(typed, \Uses.typed), (spoken, \Uses.spoken)] {
            for (key, value) in entries(of: table(counts), startingWith: start) {
                uses[key, default: Uses()][keyPath: side] += value.use.uses
            }
        }
        return uses
    }

    /// The entries that start like this, under the spelling that the user wants, without the forgotten ones. Two of them
    /// can have the same.
    func entries<Value>(of table: WordTable<Value>, startingWith start: String) -> [WordTable<Value>.Element]
    {
        guard yours.hasCorrections else {
            return table.entries(startingWith: start).filter { !yours.hides($0.key) }
        }
        return table.compactMap { key, value in
            let name = yours.corrected(key)
            return name.utf8.starts(with: start.utf8) && !yours.hides(key) ? (name, value) : nil
        }
    }

    /// For each run of words in a longer phrase, how often that phrase was used.
    private static func longestUses(of phrases: [String: Uses]) -> [String: Int] {
        var longest: [String: Int] = [:]
        for (key, uses) in phrases {
            let words = MemoryKey.words(of: key)
            for length in MemoryKey.wordsInPhrase where length < words.count {
                for start in 0...(words.count - length) {
                    let part = words[start..<(start + length)].joined(separator: " ")
                    longest[part] = max(longest[part] ?? 0, uses.all)
                }
            }
        }
        return longest
    }

    // MARK: One word

    /// Whether the bar may offer all words of a text. Speech recognition invents spellings, so a word that was only heard
    /// has to be typed once, or the user has to say that it is right.
    func isOffered(_ key: String, with vocabulary: Vocabulary) -> Bool {
        yours.pieces(of: key).allSatisfy {
            $0.isOfUser || MemoryKey.isLetter($0.name) || vocabulary.word($0.name) != nil
                || typed.hasSeen($0.name)
        }
    }

    /// Whether the word is the user's own: he has used it more than once, or has added it.
    func isLearned(_ key: String, with vocabulary: Vocabulary) -> Bool {
        // A spelling that he has corrected is a mistake, however often he has used it.
        guard !yours.hides(key), yours.corrected(key) == key else { return false }
        return yours.contains(key)
            || (typed.words[key] != nil || spoken.words[key] != nil) && isOffered(key, with: vocabulary)
    }

    /// Whether the user wants to see none of this.
    func hides(_ text: String) -> Bool { yours.hides(MemoryKey.key(text)) }

    /// As the user writes it, or as a list does.
    func written(_ key: String, with vocabulary: Vocabulary) -> String {
        yours.pieces(of: key).map { piece in
            let word = piece.name
            // Speech recognition takes many words for names, so the keys decide where there are any.
            return yours.entry(word)?.text ?? (typed.words[word] ?? spoken.words[word])?.capitals
                ?? vocabulary.word(word)?.text ?? word
        }
        .joined(separator: " ")
    }
}

extension [String: Memory.Uses] {
    /// Takes what is here too out of the list with the longer texts, and adds it.
    ///
    /// - Parameter isInItself: if each use of the longer text was counted for the shorter one too.
    fileprivate mutating func merge(from other: inout Self, isInItself: (String) -> Bool) {
        for name in keys {
            guard let more = other.removeValue(forKey: name), !isInItself(name) else { continue }
            self[name]?.typed += more.typed
            self[name]?.spoken += more.spoken
        }
    }
}

/// One thing that was learned, as the app shows it.
public struct MemoryItem: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable, CaseIterable {
        case word
        /// Three to five words that belong together, or several that the user has added.
        case phrase
        /// Two words of which the second often follows the first.
        case next
        /// An emoji that the user takes for a word.
        case emoji
    }

    /// Fewer uses are not worth showing, and no reason to ask.
    static let leastUses = 3
    /// A phrase that is a part of a longer one this often is not shown beside it.
    static let mostlyPart = 0.8

    public let kind: Kind
    /// As it is offered, for example "Nethmi" or "let me know". For an emoji, the word that it stands for.
    public let text: String
    public let emoji: String?
    /// Other spellings that count for it since the user has corrected them, in small letters.
    public let was: [String]
    /// How often it was typed, and how often it was dictated.
    public let typed: Int
    public let spoken: Int
    /// "Always offer it first."
    public let isPinned: Bool
    public let isAddedByUser: Bool
    /// False for ordinary English, for what was rarely used, and for words that wait for an answer. A search finds them.
    public let isShown: Bool
    /// False for a word that was heard and never typed.
    public let isOffered: Bool
    /// Whether to ask the user if the word is right.
    public let isQuestion: Bool

    public var id: String { "\(kind) \(name)" }

    /// For looking it up, in small letters.
    var key: String { MemoryKey.key(text) }
    var name: String { emoji.map { "\($0) \(key)" } ?? key }
}

extension [MemoryItem] {
    /// What the app asks about, most used first. Answer with `save`, or with `confirm` or `forget` of `yours`.
    public var questions: [MemoryItem] { Array(lazy.filter(\.isQuestion).prefix(20)) }

    /// All items with a word that starts like this, also those that are not shown. The best ones first.
    public func search(_ text: String) -> [MemoryItem] {
        let query = MemoryKey.key(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !query.isEmpty else { return [] }
        let starting = filter { $0.key.hasPrefix(query) }
        return starting
            + filter { !$0.key.hasPrefix(query) && ($0.key.contains(" " + query) || $0.emoji == query) }
    }
}
