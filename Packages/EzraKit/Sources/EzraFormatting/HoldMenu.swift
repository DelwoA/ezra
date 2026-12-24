import CoreGraphics
import Foundation

/// What holding a key offers besides what a tap does.
public struct KeyMenu: Equatable, Sendable {
    /// What a tap types. It is chosen from the start. Nil for 123, where a tap types nothing.
    public let plain: String?
    /// Always lowercase for letters, like the keys.
    public let others: [String]

    public var count: Int { others.count + (plain == nil ? 0 : 1) }

    /// From left to right. The plain one takes the place above the finger, and the others keep their order.
    public func items(plainAt index: Int) -> [String] {
        guard let plain else { return others }
        var items = others
        items.insert(plain, at: index)
        return items
    }

    static let accents: [String: [String]] = [
        "a": ["à", "á", "â", "ä", "æ", "ã", "å"],
        "c": ["ç", "ć", "č"],
        "e": ["è", "é", "ê", "ë", "ē"],
        "i": ["î", "ï", "í", "ī", "ì"],
        "l": ["ł"],
        "n": ["ñ", "ń"],
        "o": ["ô", "ö", "ò", "ó", "œ", "ø"],
        "s": ["ß", "ś", "š"],
        "u": ["û", "ü", "ù", "ú", "ū"],
        "y": ["ÿ"],
        "z": ["ž", "ź", "ż"],
    ]
    static let quickSymbols = [".", ",", "?", "!", "@", "-", "'"]
}

extension KeyLayout {
    /// Nil for a key that does nothing else when it is held.
    public func menu(for key: Key) -> KeyMenu? {
        guard layer == .letters else { return nil }
        switch key {
        case .character(let letter):
            return KeyMenu.accents[letter].map { KeyMenu(plain: letter, others: $0) }
        case .layer(.numbers): return KeyMenu(plain: nil, others: KeyMenu.quickSymbols)
        case .shift, .delete, .space, .enter, .layer, .globe: return nil
        }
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
        guard abs(point.y - row.frame.midY) < (isHeld ? Self.slideReach : Self.tapReach) else { return nil }
        let index = Int(((point.x + offset - row.frame.minX) / row.itemWidth).rounded(.down))
        // A slide that goes a little too far still means the last item. A tap beside the bar closes it.
        let beyond = isHeld ? 1 : 0
        guard index >= -beyond, index < row.count + beyond else { return nil }
        return min(max(index, 0), row.count - 1)
    }
}
