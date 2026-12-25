import Foundation

/// Finds emoji by their words, in the file that `scripts/update-emoji-list.py` makes for each language.
///
/// Each search goes through the whole file, which takes less time than drawing one key. So nothing is prepared or kept.
public struct EmojiWords: Sendable {
    /// In the order of the panel, and not sorted: every search goes through all of them.
    private let lines: SortedLines

    public init(_ data: Data) { lines = SortedLines(data) }

    /// The name of the file, without its extension.
    public static func fileName(for language: String) -> String { "emoji-\(language)" }

    /// Each word that was typed has to begin a word of the emoji, in any order.
    ///
    /// - Returns: the best first. Nil if no word was typed.
    public func find(_ typed: String, in list: EmojiList, memory: EmojiMemory) -> [Emoji]? {
        let wanted = Self.words(of: typed).map { Array($0.utf8) }
        guard !wanted.isEmpty else { return nil }
        let used = Self.places(of: memory.used)
        let wellKnown = Self.places(of: Self.wellKnownOnes)
        var matches: [Match] = []
        lines.forEachLine(startingWith: "") { line in
            guard let end = line.firstIndex(of: SortedLines.space),
                let fit = Fit(of: wanted, in: line[(end + 1)...])
            else { return }
            let text = String(decoding: line[..<end], as: UTF8.self)
            matches.append(
                Match(
                    text: text, fit: fit, used: used[text] ?? .max, wellKnown: wellKnown[text] ?? .max,
                    order: matches.count))
        }
        return list.emoji(for: matches.sorted { $0.rank < $1.rank }.map(\.text))
    }

    /// In small letters, without accents and signs. `words` in the script does the same to what is in the file.
    static func words(of text: String) -> [String] {
        var plain = String.UnicodeScalarView()
        for scalar in text.lowercased().decomposedStringWithCanonicalMapping.unicodeScalars {
            switch scalar {
            case _ where scalar.isLatinAccent: continue
            case "'", "’", "‘": continue
            // Without its stops, "U.S." is a word and not two.
            case ".": continue
            default: plain.append(isPartOfWord(scalar) ? scalar : " ")
            }
        }
        return String(plain).precomposedStringWithCanonicalMapping.split(separator: " ").map(String.init)
    }

    private static func isPartOfWord(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
            .decimalNumber, .letterNumber, .otherNumber, .nonspacingMark, .spacingMark, .enclosingMark:
            true
        default: false
        }
    }

    private static func places(of texts: [String]) -> [String: Int] {
        Dictionary(texts.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
    }
}

extension Unicode.Scalar {
    /// Only the accents of Latin letters. In Sinhala, the signs above and below a letter are its vowels.
    var isLatinAccent: Bool { ("\u{300}"..."\u{36F}").contains(self) }
}

/// An emoji that fits what was typed.
private struct Match {
    let text: String
    let fit: Fit
    /// The places among the ones used most and the well known ones. The last possible number for an emoji without one.
    let used: Int
    let wellKnown: Int
    /// In the file.
    let order: Int

    private var isKnown: Bool { min(used, wellKnown) < .max }

    /// A whole word is better than the beginning of one. Then come the emoji that the user or everybody uses: without
    /// this, "love" would begin with a love letter, and "sad" with a face that is relieved. Then a word of the name is
    /// better than another word, and the rest is the order of the use, of the well known ones, and of the panel.
    var rank: (Int, Int, Int, Int, Int, Int) {
        (fit.begun, isKnown ? 0 : 1, fit.besides, used, wellKnown, order)
    }
}

/// How well the words of one emoji fit what was typed.
private struct Fit {
    /// How many typed words are only the beginning of one.
    var begun = 0
    /// How many are not in the name.
    var besides = 0

    private static let bar = UInt8(ascii: "|")

    /// Nil if a typed word begins no word of the emoji.
    init?(of wanted: [[UInt8]], in words: UnsafeRawBufferPointer.SubSequence) {
        for typed in wanted {
            // The best place so far: 0 for a whole word of the name, 1 for a whole other word, then the beginnings.
            var best = 4
            var isName = true
            var start = words.startIndex
            while start < words.endIndex, best > 0 {
                if words[start] == Self.bar { isName = false }
                var end = start
                while end < words.endIndex, words[end] != SortedLines.space { end += 1 }
                if end - start >= typed.count, words[start] == typed[0],
                    words[start..<(start + typed.count)].elementsEqual(typed)
                {
                    best = min(best, (end - start == typed.count ? 0 : 2) + (isName ? 0 : 1))
                }
                start = end + 1
            }
            guard best < 4 else { return nil }
            begun += best / 2
            besides += best % 2
        }
    }
}

extension EmojiWords {
    /// The emoji that people mean most often, best known first. Written by hand for this project: Unicode does not say
    /// how often an emoji is used.
    static let wellKnownOnes = wellKnown.split(whereSeparator: \.isWhitespace).map(String.init)

    private static let wellKnown = """
        ❤️ 😂 👍 🙏 😭 😊 🔥 😍 🎉 🥰 😘 😁 👀 😅 🤣 💯 ✨ 🥳 😎 👏 😢 🤔 💪 👌 🙌 🎂 💀 👎 🤦 🤷 👋
        ✅ ❌ ⭐ 😉 🙂 😀 😃 😄 😆 😋 🤩 😱 😡 😴 🤗 🙄 😏 😔 😳 🥺 🤯 😇 🤪 🤤 😜 🤢 🤮 🤒 🤧 🥵 🥶
        😬 🤫 😷 🤓 😈 👻 🤡 💩 🤖 👽 💔 💕 💖 💙 💚 💛 🧡 💜 🖤 🤍 🤎 💋 ✌️ 🤞 🤝 👊 ✊ 🤘 👇
        👉 👈 👆 💅 🧠 👶 💃 🕺 🎅 ☀️ 🌙 🌈 ☁️ 🌧️ ❄️ ⚡ 💧 🌊 🌍 🌸 🌹 🌻 🌴 🎄 🍀 🐶 🐱 🐵 🦁
        🐘 🦋 🐝 🐢 🐍 🐟 🍕 🍔 🍟 🍎 🍌 🍓 🍉 🍰 🍫 🍦 🍿 🍚 🍛 🍜 🍳 🍞 ☕ 🍵 🍺 🍷 🍻 🥂 🍾 ⚽
        🏏 🏀 🏆 🥇 🎮 🎵 🎶 🎸 🎤 🎬 🎨 🎁 🎈 🚗 ✈️ 🚀 🚲 🚌 🏠 🏖️ 📱 💻 📷 💡 💰 💸 📚 ✏️ 📍 📅
        ⏰ 🔒 🔑 📞 ✉️ 🛒 💊 ⚠️ ❓ ❗ ♻️ 🎓 💍 👑 💤 💥 🇺🇸
        """
}
