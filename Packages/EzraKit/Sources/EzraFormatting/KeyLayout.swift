import CoreGraphics
import Foundation

public enum KeyLayer: Equatable, Sendable {
    case letters
    /// 123
    case numbers
    /// #+=
    case symbols
    /// The emoji panel, which has only two keys of its own.
    case emoji
}

public enum Key: Hashable, Sendable {
    /// Always lowercase for letters. `ShiftState` decides what is typed.
    case character(String)
    case shift
    case delete
    case space
    case enter
    case layer(KeyLayer)
    /// Switches to the next keyboard. The view puts a real control here, because iOS needs its touches.
    case globe

    /// After these, the letters come back from the numbers and symbols.
    public var leadsToLetters: Bool {
        switch self {
        case .space, .enter, .character("'"), .character("’"): true
        case .character, .shift, .delete, .layer, .globe: false
        }
    }

    /// 123, #+= and ABC change the keys in place.
    var changesLayer: Bool {
        switch self {
        case .layer(.letters), .layer(.numbers), .layer(.symbols): true
        case .layer(.emoji), .character, .shift, .delete, .space, .enter, .globe: false
        }
    }
}

/// Which keys there are, and where. Sizes are in points.
public struct KeyLayout: Sendable {
    /// Which key, and which of the two if it is there twice: with the keys in two halves, G, V and the space bar stand on
    /// both sides. They do the same, but only the one under the finger may look pressed.
    public struct Place: Hashable, Sendable {
        public let key: Key
        /// The one on the right half.
        public let isSecond: Bool

        public init(_ key: Key, isSecond: Bool = false) {
            self.key = key
            self.isSecond = isSecond
        }
    }

    public struct Slot: Sendable {
        public let place: Place
        public var key: Key { place.key }
        /// What is drawn.
        public let frame: CGRect
        /// What reacts to a touch. These cover the whole view, so there are no dead gaps between keys.
        public let touchFrame: CGRect
    }

    private struct Row {
        /// Widths are in units of one letter key. The row is centred.
        var keys: [(key: Key, width: CGFloat)]
        /// From one edge to the other. The space bar gets what the other keys leave, and where there is none, a gap
        /// stays behind the first key.
        var fills = false
        var hasEdgeGaps = false
    }

    private static let columns: CGFloat = 10
    /// The keys at both ends of the third row are drawn a little smaller than what reacts, which sets them
    /// apart from the letters.
    private static let edgeGap: CGFloat = 0.2
    private static let enterWidth: CGFloat = 2.5
    /// 123, the emoji key, and the globe where there is one.
    private static let bottomWidth: CGFloat = 1.25
    /// Beside the space bar, no key reacts on less, however narrow the phone is.
    private static let fingerWidth: CGFloat = 44

    /// Nil for the row below something else.
    public let layer: KeyLayer?
    /// False for signs that stand on the ground of the keyboard.
    public let hasShapes: Bool
    let money: MoneySign
    private let rows: [Row]

    /// The row below the copies, with room for a note after ABC.
    ///
    /// As wide as the keys at both ends of the third row, and ABC a little wider.
    public static let clipboard = belowPanel([
        (.layer(.letters), 64 / 39), (.enter, 51 / 39), (.delete, 51 / 39),
    ])

    /// The row below the emoji. Its two keys are signs without a shape, in one line with the symbols of the groups, and
    /// where Apple's keyboard has them.
    public static let emoji = belowPanel([(.layer(.letters), 1.2), (.delete, 1)], hasShapes: false)

    /// Below something that stands where the other keys were: the first key at the left, and the others at the right.
    private static func belowPanel(_ keys: [(Key, CGFloat)], hasShapes: Bool = true) -> KeyLayout {
        KeyLayout(
            layer: nil, hasShapes: hasShapes, money: MoneySign(), rows: [Row(keys: keys, fills: true)])
    }

    /// The full keyboard: three rows of characters, and a row with the space bar. For the emoji, only the row below
    /// them, with room for the groups between its two keys.
    ///
    /// - Parameter money: what is on the key for it.
    public static func qwerty(
        _ layer: KeyLayer, showsGlobe: Bool, money: MoneySign = MoneySign()
    ) -> KeyLayout {
        let characters: [String]
        let left: Key
        switch layer {
        case .letters: (characters, left) = (["qwertyuiop", "asdfghjkl", "zxcvbnm"], .shift)
        case .numbers:
            (characters, left) = (["1234567890", "-/:;()$&@\"", ".,?!'"], .layer(.symbols))
        case .symbols:
            (characters, left) = (["[]{}#%^*+=", "_\\|~<>€£¥•", ".,?!'"], .layer(.numbers))
        case .emoji: return emoji
        }
        let third = characters[2]
        // Five punctuation keys share the space of seven letters.
        let width = 7 / CGFloat(third.count)
        var bottom: [Key] = [.layer(layer == .letters ? .numbers : .letters), .layer(.emoji)]
        if showsGlobe { bottom.insert(.globe, at: 0) }
        let rows = [
            Row(keys: characters[0].map { (money.key(for: $0), 1) }),
            Row(keys: characters[1].map { (money.key(for: $0), 1) }),
            Row(
                keys: [(left, 1.5)] + third.map { (money.key(for: $0), width) } + [(.delete, 1.5)],
                hasEdgeGaps: true),
            Row(keys: bottom.map { ($0, bottomWidth) } + [(.space, 0), (.enter, enterWidth)], fills: true),
        ]
        return KeyLayout(layer: layer, hasShapes: true, money: money, rows: rows)
    }

    /// The same keyboard with other keys.
    public func showing(_ layer: KeyLayer) -> KeyLayout {
        .qwerty(layer, showsGlobe: keys.contains(.globe), money: money)
    }

    public var keys: [Key] { rows.flatMap { $0.keys.map(\.key) } }

    /// Where the letter above a pressed key is: a tile of its own, a little above the middle of the key. It is never
    /// beyond an edge of the keyboard, because iOS cuts off what is drawn there. So above the first row it is lower than
    /// Apple's, which goes on over the app.
    ///
    /// - Parameters:
    ///   - width: of the keyboard.
    ///   - room: what the keyboard has above its keys.
    public static func popupFrame(above key: CGRect, width: CGFloat, room: CGFloat) -> CGRect {
        let bottom = key.minY - 3
        let size = CGSize(width: 60, height: min(65, bottom + room))
        let x = min(max(key.midX - size.width / 2, 0), width - size.width)
        return CGRect(origin: CGPoint(x: x, y: bottom - size.height), size: size)
    }

    /// Places the keys in a view of this size, in the order in which they are read.
    ///
    /// - Parameters:
    ///   - margin: on the left and the right, besides half a gap.
    ///   - lift: how far the keys are above the middle of what a finger can hit. Not for two halves.
    ///   - isSplit: in two halves, one for each thumb. Not where that would make the keys too narrow, and not for the
    ///     row below the emoji.
    public func slots(
        in size: CGSize, spacing: CGFloat = 6, lineSpacing: CGFloat = 10, margin: CGFloat = 0,
        lift: CGFloat = 0, isSplit: Bool = false
    ) -> [Slot] {
        if isSplit, let halves = SplitKeys(self, in: size, margin: margin) {
            return halves.slots(spacing: spacing, lineSpacing: lineSpacing)
        }
        let unit = (size.width - 2 * margin) / Self.columns
        let height = size.height / CGFloat(rows.count)
        return rows.enumerated().flatMap { index, row in
            var widths = row.keys.map { $0.width * unit }
            var gap: CGFloat = 0
            if row.fills {
                let space = row.keys.firstIndex { $0.key == .space }
                for index in widths.indices where index != space {
                    widths[index] = max(widths[index], Self.fingerWidth)
                }
                let rest = max(0, Self.columns * unit - widths.reduce(0, +))
                if let space { widths[space] = rest } else { gap = rest }
            }
            let y = CGFloat(index) * height
            var x = (size.width - widths.reduce(gap, +)) / 2
            return row.keys.enumerated().map { position, item in
                let cell = CGRect(x: x, y: y, width: widths[position], height: height)
                x += widths[position] + (position == 0 ? gap : 0)
                // The first and last keys of a row also take the margin beside them.
                let left = position == 0 ? 0 : cell.minX
                let right = position == row.keys.count - 1 ? size.width : cell.maxX
                var frame = cell.insetBy(dx: spacing / 2, dy: lineSpacing / 2).offsetBy(dx: 0, dy: -lift)
                if row.hasEdgeGaps, position == 0 || position == row.keys.count - 1 {
                    frame.size.width -= Self.edgeGap * unit
                    if position > 0 { frame.origin.x += Self.edgeGap * unit }
                }
                return Slot(
                    place: Place(item.key), frame: frame,
                    touchFrame: CGRect(x: left, y: y, width: right - left, height: height))
            }
        }
    }
}

/// Shift: a tap makes the next letter a capital, and a double tap locks it. It also turns itself on, where the field
/// wants a capital.
public struct ShiftState: Equatable, Sendable {
    public enum Mode: Equatable, Sendable {
        case off
        case nextLetter
        case locked

        /// How a character looks on its key, and what it types.
        public func apply(to character: String) -> String {
            // The capital of the first would be two letters, and nobody expects those from one key. The capital of the
            // second is the plain I, which has a place of its own.
            self == .off || ["ß", "ı"].contains(character) ? character : character.uppercased()
        }
    }

    /// Where the cursor is, as far as anybody knows.
    private struct Place: Equatable, Sendable {
        var before: String?
        var hasSelection = false
        var field: UUID?
    }

    /// A finger on shift.
    private struct Press: Equatable, Sendable {
        /// Lifting it without a letter then turns shift off.
        let wasOn: Bool
        var hasTyped = false
    }

    static let doubleTapInterval: TimeInterval = 0.3
    /// For so long after a key, iOS may still report the text from before it.
    static let settling: TimeInterval = 0.2

    public private(set) var mode = Mode.off
    private var lastTap: TimeInterval?
    private var press: Press?

    private var place: Place?
    /// What this place asks for.
    private var wanted = Mode.off
    /// The user has tapped shift here. Until something changes, the place has no say.
    private var isChosen = false
    /// The text before the cursor when the last key was pressed.
    private var previous: String?
    private var lastKey: TimeInterval?

    public init() {}

    /// The user does not want the capital that this place asks for.
    public var isTakenBack: Bool { isChosen && mode == .off }

    /// Nothing can be seen before the cursor. A report that is only late does not count.
    public var showsNothing: Bool { place?.before?.isEmpty ?? true }

    /// What stands before the cursor. For a moment after a key, iOS may still show the text from before it.
    ///
    /// - Parameter shown: what iOS shows.
    public func textBefore(_ shown: String, at time: TimeInterval) -> String {
        isSettling(at: time) ? place?.before ?? shown : shown
    }

    // MARK: The key

    /// A finger lands on shift. Until it lifts, every letter is a capital.
    ///
    /// - Parameter time: in seconds, from a clock that never goes back.
    public mutating func press(at time: TimeInterval) {
        let isDoubleTap = lastTap.map { time - $0 <= Self.doubleTapInterval } ?? false
        isChosen = true
        if mode == .locked {
            press = Press(wasOn: true)
            lastTap = nil
        } else if isDoubleTap {
            press = Press(wasOn: false)
            mode = .locked
            lastTap = nil
        } else {
            press = Press(wasOn: mode != .off)
            mode = .nextLetter
            lastTap = time
        }
    }

    /// The finger on shift lifts.
    ///
    /// - Parameter isTap: false if iOS took it away, or if it slid to a letter.
    public mutating func lift(isTap: Bool = true) {
        guard let press else { return }
        self.press = nil
        if press.hasTyped || !isTap {
            isChosen = false
            if mode != .locked { mode = wanted }
        } else if press.wasOn {
            mode = .off
        }
    }

    public mutating func tap(at time: TimeInterval) {
        press(at: time)
        lift()
    }

    /// Turns capitals on until the next tap. For VoiceOver, where two quick taps are not possible.
    public mutating func lock() {
        mode = .locked
        lastTap = nil
    }

    /// Returns what a character key types, and ends a single shift.
    public mutating func type(_ character: String) -> String {
        lastTap = nil
        let text = mode.apply(to: character)
        press?.hasTyped = true
        if mode == .nextLetter, press == nil { mode = .off }
        return text
    }

    /// The letters come back, from the numbers or from a panel. That ends caps lock too, as on Apple's keyboard.
    public mutating func startOver() {
        press = nil
        lastTap = nil
        isChosen = false
        mode = wanted
    }

    // MARK: The place

    /// The keyboard has changed the text. iOS reports it later, and nobody has to wait for that.
    ///
    /// - Parameters:
    ///   - before: what iOS showed before the cursor when the key was pressed.
    ///   - deleted: how many characters went, before the others came.
    public mutating func textChanged(
        from before: String?, deleting deleted: Int = 0, inserting text: String = "", capitals: Capitals,
        at time: TimeInterval
    ) {
        let isLate = before == nil || isSettling(at: time) && before == previous
        let old = isLate ? place?.before ?? before : before
        previous = old
        lastKey = time
        lastTap = nil
        isChosen = false
        press?.hasTyped = true
        place = Place(before: old.map { $0.dropLast(deleted) + text }, field: place?.field)
        follow(capitals)
    }

    /// iOS reports the text or the cursor.
    ///
    /// - Parameter hasText: asked only if nothing can be seen around the cursor.
    /// - Returns: true in another field than before. Shift then starts over.
    public mutating func follow(
        _ cursor: CursorContext, hasText: () -> Bool, capitals: Capitals, at time: TimeInterval
    ) -> Bool {
        // iOS says nothing about the field for a moment while text changes. The next report counts.
        guard let field = cursor.field else { return false }
        let isNewField = place?.field.map { $0 != field } ?? false
        if isNewField { self = ShiftState() }
        let isKnown =
            !cursor.before.isEmpty || !cursor.after.isEmpty || cursor.hasSelection || !hasText()
        let new = Place(
            before: isKnown ? cursor.before : nil, hasSelection: cursor.hasSelection, field: field)
        if isSettling(at: time), new.before != place?.before, new.before == nil || new.before == previous {
            // This is not news, but the text from before the last key.
            place?.field = field
        } else {
            // Nobody moves the cursor so soon after a key. iOS only shows less or more of the same text.
            if new != place, !isSettling(at: time) { isChosen = false }
            place = new
        }
        follow(capitals)
        return isNewField
    }

    private func isSettling(at time: TimeInterval) -> Bool {
        lastKey.map { time - $0 <= Self.settling } ?? false
    }

    private mutating func follow(_ capitals: Capitals) {
        wanted = capitals.shift(after: place?.before)
        if mode != .locked, press == nil, !isChosen { mode = wanted }
    }
}

/// How fast a held delete key works.
public enum DeleteRepeat {
    // The times of Apple's keyboard, as others have measured them.
    public static let delay: TimeInterval = 0.5
    public static let interval: TimeInterval = 0.1
    /// After this many characters, about 2.5 seconds, whole words go.
    static let charactersBeforeWords = 20
    /// Words are slower, so that the user can stop in time.
    static let ticksPerWord = 2

    /// How many characters to delete on a repeat. `tick` counts from 1.
    public static func count(tick: Int, before context: String?) -> Int {
        guard tick > charactersBeforeWords, let context, !context.isEmpty else { return 1 }
        guard (tick - charactersBeforeWords) % ticksPerWord == 1 else { return 0 }
        return max(1, lastWordLength(in: context))
    }

    /// For a swipe to the left on delete: how much of the last word is still there. The finger already deleted
    /// one character when it landed.
    ///
    /// - Parameter context: what was before the cursor when the finger landed.
    public static func restOfWord(before context: String?, hadSelection: Bool) -> Int {
        // The first delete removed the selection, and the word in front of it was never meant.
        guard !hadSelection, let context else { return 0 }
        return max(0, lastWordLength(in: context) - 1)
    }

    /// They end a word, so that "well-known" and an address go in parts.
    private static let marksBetweenWords: Set<Character> = ["-", "/", ".", "_"]

    /// With the spaces and the marks after it.
    private static func lastWordLength(in context: String) -> Int {
        let spaces = context.reversed().prefix(while: \.isWhitespace).count
        let marks = context.reversed().dropFirst(spaces).prefix(while: marksBetweenWords.contains).count
        let word = context.reversed().dropFirst(spaces + marks).prefix {
            !$0.isWhitespace && !marksBetweenWords.contains($0)
        }
        return spaces + marks + word.count
    }
}
