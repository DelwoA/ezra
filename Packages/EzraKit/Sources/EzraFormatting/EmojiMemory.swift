import Foundation

/// What the emoji panel remembers between two uses: the last emoji, and the skin tones that were chosen.
///
/// It says something about what a person types, so it holds no more than the panel shows, and never leaves the
/// keyboard. docs/PRIVACY.md names both limits.
public struct EmojiMemory: Codable, Equatable, Sendable {
    /// A little more than one row on the widest iPhone, on its side.
    static let recentLimit = 24
    static let toneLimit = 60
    /// They fill the row until enough others were used.
    static let popular = ["👍", "❤️", "😂", "🙏", "🎉", "😊", "🔥", "👀", "😍", "😭"]

    private struct Choice: Codable, Equatable {
        let emoji: String
        let toned: String
    }

    /// Without tones, the last one first.
    private(set) var recent: [String] = []
    /// The last choice first.
    private var tones: [Choice] = []

    public init() {}

    /// Starts empty if the data cannot be read.
    public init(data: Data?) {
        self = data.flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? Self()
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

    /// - Parameter text: one of the emoji's variants, which was typed.
    public mutating func use(_ text: String, of emoji: Emoji) {
        recent = [emoji.text] + recent.filter { $0 != emoji.text }.prefix(Self.recentLimit - 1)
        guard text != self.text(of: emoji) else { return }
        tones.removeAll { $0.emoji == emoji.text }
        // Yellow needs no entry.
        guard text != emoji.text else { return }
        tones = [Choice(emoji: emoji.text, toned: text)] + tones.prefix(Self.toneLimit - 1)
    }

    /// The row above the groups: the last ones first.
    public func firstRow(of list: EmojiList, count: Int) -> [Emoji] {
        let others = Self.popular.filter { !recent.contains($0) }
        return Array(list.emoji(for: recent + others).prefix(count))
    }
}
