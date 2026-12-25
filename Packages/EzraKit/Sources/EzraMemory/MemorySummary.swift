import EzraFormatting
import Foundation

/// The sentences on the page: a few of the words that were learned, and how much of it is English.
///
/// scripts/update-strings.sh copies the texts into the app's string catalog, which is why they name the main bundle.
public struct MemorySummary: Equatable, Sendable {
    /// One sentence about one kind of entry.
    public struct Sentence: Equatable, Identifiable, Sendable {
        public let kind: MemoryItem.Kind
        /// Best first, and never empty.
        public let items: [MemoryItem]
        public var id: MemoryItem.Kind { kind }

        /// A piece of a sentence that stays on one line, if there is room for it.
        public enum Piece: Equatable, Sendable {
            /// A word of the sentence itself.
            case plain(String)
            /// What was learned, with the marks that touch it.
            case item(MemoryItem, before: String, after: String)
        }

        /// The whole sentence, cut at its spaces.
        public func pieces(bundle: Bundle = .main, locale: Locale = .current) -> [Piece] {
            // Signs that no text has stand for the entries, so that the catalog decides what is around them.
            let signs = items.indices.map { String(Self.sign(for: $0)) }
            let list = signs.formatted(.list(type: .and).locale(locale))
            return text(with: list, bundle: bundle, locale: locale).split(whereSeparator: \.isWhitespace)
                .map(piece)
        }

        private func piece(_ word: Substring) -> Piece {
            for (index, item) in items.enumerated() {
                guard let place = word.firstIndex(of: Self.sign(for: index)) else { continue }
                return .item(
                    item, before: String(word[..<place]), after: String(word[word.index(after: place)...]))
            }
            return .plain(String(word))
        }

        private static func sign(for index: Int) -> Character {
            // The first of the private characters of Unicode. There are 6,400 of them.
            Character(Unicode.Scalar(0xE000 + UInt32(index)) ?? " ")
        }

        /// Apple's tools allow plural forms only for a sentence that says the number, so one entry has a sentence of its
        /// own.
        private func text(with list: String, bundle: Bundle, locale: Locale) -> String {
            switch (kind, items.count) {
            case (.word, 1):
                String(localized: "A word that is yours: \(list).", bundle: bundle, locale: locale)
            case (.word, _):
                String(localized: "Words that are yours: \(list).", bundle: bundle, locale: locale)
            case (.phrase, _):
                String(localized: "You often say \(list).", bundle: bundle, locale: locale)
            case (.next, 1):
                String(localized: "Two words that go together: \(list).", bundle: bundle, locale: locale)
            case (.next, _):
                String(localized: "These go together: \(list).", bundle: bundle, locale: locale)
            case (.emoji, _):
                String(localized: "Your emoji: \(list).", bundle: bundle, locale: locale)
            }
        }
    }

    /// How much of what the user writes no English list knows.
    public enum Mixture: Equatable, Sendable {
        case english
        /// About one word in so many.
        case oneIn(Int)
        case mostlyOther
    }

    /// 25 in all. More of them would be a list, and there is one.
    static let most: [(kind: MemoryItem.Kind, count: Int)] = [
        (.word, 10), (.phrase, 5), (.next, 5), (.emoji, 5),
    ]
    /// Before that, a few names would change the picture.
    static let leastWords = 200

    /// Nil as long as there is too little to go by.
    public let mixture: Mixture?
    public let sentences: [Sentence]
    /// How many entries the list has.
    public let count: Int
    /// Nothing is stored at all. Ordinary words are not in the list and only a search finds them, so there can be some
    /// while `count` is 0.
    public let isEmpty: Bool

    /// - Parameters:
    ///   - words: how many words the user has finished.
    ///   - unknown: how many of them no English list knows.
    public init(_ items: [MemoryItem], words: Int, unknown: Int) {
        let shown = items.filter(\.isShown)
        count = shown.count
        isEmpty = items.isEmpty
        // In the order of the page.
        sentences = Self.most.compactMap { kind, most in
            let best = shown.filter { $0.kind == kind }.bestFirst.prefix(most)
            return best.isEmpty ? nil : Sentence(kind: kind, items: Array(best))
        }
        mixture = Self.mixture(words: words, unknown: unknown)
    }

    private static func mixture(words: Int, unknown: Int) -> Mixture? {
        guard words >= leastWords else { return nil }
        let share = Double(unknown) / Double(words)
        if share < 0.05 { return .english }
        return share > 0.5 ? .mostlyOther : .oneIn(max(2, Int((1 / share).rounded())))
    }
}

extension [MemoryItem] {
    /// What the user wants first, then the most used. Something that was just added is not at the end of a long list.
    public var bestFirst: [MemoryItem] {
        enumerated().sorted { left, right in
            func rank(_ item: MemoryItem) -> (Int, Int) {
                (item.isPinned ? 1 : 0, item.typed + item.spoken + (item.isAddedByUser ? 30 : 0))
            }
            let ranks = (rank(left.element), rank(right.element))
            return ranks.0 != ranks.1 ? ranks.0 > ranks.1 : left.offset < right.offset
        }.map(\.element)
    }
}

/// How well the keyboard guesses, for the chart: in how many of 100 cases a word was in the bar before it was finished.
public enum MemoryProgress: Equatable, Sendable {
    /// Nobody can see a direction in one bar.
    case tooEarly(first: Int?)
    /// One number for each 1,000 finished words, oldest first.
    case blocks([Int])

    /// - Parameter offered: as in `Memory`.
    public init(offeredByThousand offered: [Int]) {
        let shares = offered.map { Int((Double($0) / 10).rounded()) }
        self = shares.count < 2 ? .tooEarly(first: shares.first) : .blocks(shares)
    }
}
