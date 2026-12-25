import CoreGraphics
import Foundation

/// What holding a key offers besides what a tap does.
public struct KeyMenu: Equatable, Sendable {
    /// Chosen from the start: what a tap types, or ".com" above the full stop of a mail field. Nil for 123, where a tap
    /// types nothing.
    public let plain: String?
    /// Always lowercase for letters, like the keys.
    public let others: [String]

    public var count: Int { others.count + (plain == nil ? 0 : 1) }

    /// Some items are more than one character, and need wider places.
    public var hasWords: Bool { ([plain].compactMap(\.self) + others).contains { $0.count > 1 } }

    /// What a held key offers to somebody who cannot hold it.
    ///
    /// - Parameter tapped: what the key types anyway.
    public func items(besides tapped: String?) -> [String] {
        ([plain].compactMap(\.self) + others).filter { $0 != tapped }
    }

    /// From left to right. The plain one takes the place above the finger, and the others keep their order.
    public func items(plainAt index: Int) -> [String] {
        guard let plain else { return others }
        var items = others
        items.insert(plain, at: index)
        return items
    }

    static let accents: [String: [String]] = [
        "a": ["à", "á", "â", "ä", "æ", "ã", "å", "ā", "ǎ", "ă", "ą"],
        "c": ["ç", "ć", "č", "ċ"],
        "d": ["ď", "ð"],
        "e": ["è", "é", "ê", "ë", "ē", "ė", "ę", "ě", "ẽ"],
        "g": ["ğ", "ġ"],
        "h": ["ħ"],
        "i": ["î", "ï", "í", "ī", "į", "ì", "ı", "ĩ", "ǐ"],
        "k": ["ķ"],
        "l": ["ł", "ľ", "ļ"],
        "n": ["ñ", "ń", "ň", "ņ"],
        "o": ["ô", "ö", "ò", "ó", "œ", "ø", "ō", "õ", "ő", "ǒ"],
        "r": ["ř"],
        "s": ["ß", "ś", "š", "ş", "ș"],
        "t": ["ț", "ť", "þ"],
        "u": ["û", "ü", "ù", "ú", "ū", "ų", "ů", "ű", "ũ", "ǔ"],
        "w": ["ŵ"],
        "y": ["ÿ", "ŷ", "ý"],
        "z": ["ž", "ź", "ż"],
    ]
    /// On the layers with numbers and symbols. The key for money has its own.
    static let signs: [String: [String]] = [
        "0": ["°"],
        // The two dashes that are longer than a hyphen.
        "-": ["\u{2013}", "\u{2014}", "•"],
        "/": ["\\"],
        "&": ["§"],
        "\"": ["«", "»", "„", "“", "”"],
        ".": ["…"],
        "?": ["¿"],
        "!": ["¡"],
        "'": ["`", "‘", "’"],
        "%": ["‰"],
        "=": ["≈", "≠"],
    ]
    static let quickSymbols = [".", ",", "?", "!", "@", "-", "'"]
}

extension KeyLayout {
    /// Nil for a key that does nothing else when it is held.
    public func menu(for key: Key) -> KeyMenu? {
        // Apple's pad has all three on one key, and more behind it.
        if isPad { return key == .character("+") ? KeyMenu(plain: "+", others: ["*", "#"]) : nil }
        return switch (layer, key) {
        case (.letters, .character(WebEndings.com)): KeyMenu(plain: WebEndings.com, others: endings.others)
        case (.letters, .character(".")) where field == .mail:
            KeyMenu(plain: WebEndings.com, others: endings.others)
        case (.letters, .character(let letter)):
            KeyMenu.accents[letter].map { KeyMenu(plain: letter, others: $0) }
        case (.letters, .layer(.numbers)): KeyMenu(plain: nil, others: KeyMenu.quickSymbols)
        case (.numbers, .character(money.sign)): KeyMenu(plain: money.sign, others: money.menu)
        case (.numbers, .character(let sign)), (.symbols, .character(let sign)):
            KeyMenu.signs[sign].map { KeyMenu(plain: sign, others: $0) }
        default: nil
        }
    }
}

/// One item of a Row. What is drawn, what VoiceOver says and what a test finds it by are separate parts: a bar over
/// something the user has copied must not read that aloud, nor name it in the tree that other tools can see.
public struct HoldItem: Equatable, Sendable {
    /// Nil for an item that is only a symbol.
    public let title: String?
    /// The name of an SF Symbol, in front of the title.
    public let symbol: String?
    public let spoken: String
    public let identifier: String
    /// One sign that is typed. VoiceOver would otherwise be silent on a comma.
    public let isCharacter: Bool
    /// It takes something away for good.
    public let isDestructive: Bool

    /// A letter, a symbol or an emoji. It is drawn, spoken and named as what it is.
    public init(character: String) {
        title = character
        symbol = nil
        spoken = character
        identifier = "row-\(character)"
        isCharacter = true
        isDestructive = false
    }

    /// Anything else.
    ///
    /// - Parameters:
    ///   - place: from left to right, beginning with 0. The identifier comes from it and never from the title, which can
    ///     be a text that the user has copied.
    ///   - spoken: says what the item does. It must not hold a copied text either.
    public init(
        title: String?, symbol: String? = nil, spoken: String, place: Int, isDestructive: Bool = false
    ) {
        self.title = title
        self.symbol = symbol
        self.spoken = spoken
        identifier = "row-\(place)"
        isCharacter = false
        self.isDestructive = isDestructive
    }
}

/// Where the Row is: one straight bar of items above a held key. In points of the keyboard's own view.
public struct HoldRow: Equatable, Sendable {
    static let topMargin: CGFloat = 2
    /// Between the bar and the key.
    static let gap: CGFloat = 3

    /// Never outside the keyboard, because iOS cuts off what a keyboard draws above its top edge.
    public let frame: CGRect
    public let count: Int
    public let itemWidth: CGFloat
    /// The item straight above the middle of the key.
    public let itemAboveKey: Int

    /// - Parameters:
    ///   - key: what is held.
    ///   - width: of the keyboard.
    ///   - sideMargin: between the bar and the left or right edge of the keyboard.
    ///   - itemSize: the items get narrower where they do not all fit.
    public init(count: Int, above key: CGRect, width: CGFloat, sideMargin: CGFloat, itemSize: CGSize) {
        self.count = count
        itemWidth = min(itemSize.width, (width - 2 * sideMargin) / CGFloat(count))
        let total = itemWidth * CGFloat(count)
        // As many items to the left of the key as to its right, if there is room.
        let centered = key.midX - itemWidth * (CGFloat((count - 1) / 2) + 0.5)
        let x = max(sideMargin, min(centered, width - sideMargin - total))
        frame = CGRect(
            x: x, y: max(Self.topMargin, key.minY - Self.gap - itemSize.height), width: total,
            height: itemSize.height)
        itemAboveKey = min(max(0, Int(((key.midX - x) / itemWidth).rounded(.down))), count - 1)
    }

    /// Inside the bar.
    public func itemFrame(_ index: Int) -> CGRect {
        CGRect(x: CGFloat(index) * itemWidth, y: 0, width: itemWidth, height: frame.height)
    }
}

/// The steps of a menu that a held key opens: the finger slides to an item, and letting go chooses it.
///
/// Letting go without a slide leaves a menu open that has nothing chosen yet. A tap then chooses, or closes it, so
/// a hold is never the only way.
public struct HoldMenu: Equatable, Sendable {
    /// How long a finger rests on a key before the menu opens.
    public static let delay: TimeInterval = 0.35
    /// A finger that moves less than this has not moved.
    static let slideDistance: CGFloat = 9
    /// From the middle of the bar. The finger that slides is on its key, well below the bar.
    static let slideReach: CGFloat = 96
    /// A card is higher than a key. A finger that landed near its lower edge may still sink this much.
    static let slideDrop: CGFloat = 24
    static let tapReach: CGFloat = 34

    public enum LetGo: Equatable, Sendable {
        case choose(Int)
        case stayOpen
        /// The finger was on no item.
        case cancel
    }

    public let row: HoldRow
    /// The item that letting go would choose.
    public private(set) var chosen: Int?
    /// Under the finger that opened it. False once that finger has let go, or another one chooses.
    public private(set) var isHeld = true
    private let hasPlainItem: Bool
    /// Where the finger was, until it slides. Only while nothing is chosen from the start.
    private var start: CGPoint?
    private var reach = Self.slideReach
    /// How far beside the finger its item is. Near the edges and on wide keys, the plain item is not exactly above
    /// the finger. It still has to stay chosen until the finger really moves, and again when the finger comes back.
    private var offset: CGFloat = 0

    /// - Parameters:
    ///   - hasPlainItem: whether the item above the key is what a tap would have typed.
    ///   - finger: where it is when the menu opens.
    public init(row: HoldRow, hasPlainItem: Bool, finger: CGPoint) {
        self.row = row
        self.hasPlainItem = hasPlainItem
        guard hasPlainItem else {
            start = finger
            reach = max(reach, abs(finger.y - row.frame.midY) + Self.slideDrop)
            return
        }
        chosen = row.itemAboveKey
        let item = row.itemFrame(row.itemAboveKey).offsetBy(dx: row.frame.minX, dy: 0)
        let nearest = min(max(finger.x, item.minX + Self.slideDistance), item.maxX - Self.slideDistance)
        offset = nearest - finger.x
    }

    /// Another finger lands on the keyboard while the menu is open. True if that finger is meant for a key: in fast
    /// typing a letter is easily held too long. What is chosen is then typed first.
    public var nextFingerTypes: Bool { isHeld && (hasPlainItem || chosen != nil) }

    /// Returns true if the finger is on another item now, and should feel it.
    public mutating func slide(to point: CGPoint) -> Bool {
        if let start {
            guard hypot(point.x - start.x, point.y - start.y) >= Self.slideDistance else { return false }
            self.start = nil
        }
        return choose(item(at: point))
    }

    /// A finger lands in a menu that nobody holds, or that has nothing chosen yet. It chooses like any tap.
    /// Returns true if it is on an item, and should feel it.
    public mutating func land(at point: CGPoint) -> Bool {
        isHeld = false
        start = nil
        offset = 0
        return choose(item(at: point))
    }

    public mutating func letGo() -> LetGo {
        if let chosen { return .choose(chosen) }
        guard start != nil else { return .cancel }
        isHeld = false
        start = nil
        return .stayOpen
    }

    private mutating func choose(_ item: Int?) -> Bool {
        defer { chosen = item }
        return item != nil && item != chosen
    }

    private func item(at point: CGPoint) -> Int? {
        guard abs(point.y - row.frame.midY) < (isHeld ? reach : Self.tapReach) else { return nil }
        let index = Int(((point.x + offset - row.frame.minX) / row.itemWidth).rounded(.down))
        // A slide that goes a little too far still means the last item. A tap beside the bar closes it.
        let beyond = isHeld ? 1 : 0
        guard index >= -beyond, index < row.count + beyond else { return nil }
        return min(max(index, 0), row.count - 1)
    }
}
