import Foundation

/// What the emoji panel remembers between two uses: the emoji that are used most, and the skin tones that were chosen.
///
/// It says something about what a person types, so it holds no more than the panel shows, and never leaves the
/// keyboard. docs/PRIVACY.md names both limits.
///
/// Each use gives an emoji one point, and takes 2% of the points that all of them have. So the order says how often and
/// how lately each was used, without any time: what is used every day stays in front of a few new ones, and what was
/// used a lot last month goes back step by step.
public struct EmojiMemory: Codable, Equatable, Sendable {
    /// Eight columns of four, which is the first page on the widest iPhone.
    static let frequentLimit = 32
    static let toneLimit = 60
    /// What is left of the points after each use.
    static let fading = 0.98

    private struct Use: Codable, Equatable {
        /// Without its tone.
        let emoji: String
        var points: Double
    }

    private struct Choice: Codable, Equatable {
        let emoji: String
        let toned: String
    }

    private enum CodingKeys: String, CodingKey {
        case uses, tones
        /// Until build 6: only the last ones, the newest first.
        case recent
    }

    /// The one with the most points first.
    private var uses: [Use] = []
    /// The last choice first.
    private var tones: [Choice] = []

    public init() {}

    /// Starts empty if the data cannot be read.
    public init(data: Data?) {
        self = data.flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? Self()
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        tones = try values.decode([Choice].self, forKey: .tones)
        if let uses = try values.decodeIfPresent([Use].self, forKey: .uses) {
            self.uses = uses
        } else {
            // As if each had been used once, in the same order.
            for emoji in try values.decode([String].self, forKey: .recent).reversed() { count(emoji) }
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(uses, forKey: .uses)
        try values.encode(tones, forKey: .tones)
    }

    public var data: Data? { try? JSONEncoder().encode(self) }

    /// What a tap types: the emoji in the tone that was chosen last.
    public func text(of emoji: Emoji) -> String {
        // An older iOS may not draw a tone that was chosen on a newer one.
        guard emoji.takesTone else { return emoji.text }
        return tones.first { $0.emoji == emoji.text }?.toned ?? emoji.text
    }

    /// The skin tones. Nil for an emoji that does nothing else when it is held.
    public func menu(for emoji: Emoji) -> KeyMenu? {
        guard emoji.takesTone else { return nil }
        let plain = text(of: emoji)
        return KeyMenu(plain: plain, others: emoji.variants.filter { $0 != plain })
    }

    /// An emoji was typed, on the panel or above the keys.
    ///
    /// - Parameter text: one of its variants.
    public mutating func use(_ text: String, of emoji: Emoji) {
        count(emoji.text)
        guard text != self.text(of: emoji) else { return }
        tones.removeAll { $0.emoji == emoji.text }
        // Yellow needs no entry.
        guard text != emoji.text else { return }
        tones = [Choice(emoji: emoji.text, toned: text)] + tones.prefix(Self.toneLimit - 1)
    }

    private mutating func count(_ emoji: String) {
        for index in uses.indices { uses[index].points *= Self.fading }
        let points = uses.first { $0.emoji == emoji }?.points ?? 0
        // The one with the fewest points goes, but never the one that was just used.
        let others = uses.filter { $0.emoji != emoji }.prefix(Self.frequentLimit - 1)
        uses = ([Use(emoji: emoji, points: points + 1)] + others).sorted { $0.points > $1.points }
    }

    /// Whether nothing was used yet.
    public var isEmpty: Bool { uses.isEmpty }

    /// Without tones, the one that is used most first.
    var used: [String] { uses.map(\.emoji) }

    /// The first page of the panel. Until enough were used, well known ones fill it.
    public func frequent(in list: EmojiList) -> [Emoji] {
        let used = used
        let others = EmojiWords.wellKnownOnes.filter { !used.contains($0) }
        return Array(list.emoji(for: used + others).prefix(Self.frequentLimit))
    }
}
