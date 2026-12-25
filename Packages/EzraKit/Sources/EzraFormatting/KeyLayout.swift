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

    /// After these, the letters come back from the numbers and symbols. In a field for numbers, 123 does.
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
    /// both sides, and in a web search the full stop is also beside Return. They do the same, but only the one under the
    /// finger may look pressed.
    public struct Place: Hashable, Sendable {
        public let key: Key
        /// The one that is read later: on the right half, or in the last row.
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
        /// From one edge to the other. The keys without a width, such as the space bar, share what the others leave. Where
        /// there are none, a gap stays behind the first key.
        var fills = false
        var hasEdgeGaps = false
        /// A place at the left that belongs to no key.
        var indent: CGFloat = 0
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
    /// The other keys of its row get narrower before the space bar does.
    private static let spaceWidth: CGFloat = 2

    /// Nil for the pad with the digits, and for the row below something else.
    public let layer: KeyLayer?
    /// False for signs that stand on the ground of the keyboard.
    public let hasShapes: Bool
    /// Digits on large keys, as in a field that takes nothing else.
    public private(set) var isPad = false
    let money: MoneySign
    public private(set) var field = FieldKind.text
    private(set) var endings = WebEndings()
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

    /// Three columns of digits, where Apple's keyboard has them. The globe takes the empty place below the 7, or shares it
    /// with the sign.
    ///
    /// - Parameter sign: such as the decimal sign of the region. Nil if the field wants only digits.
    public static func pad(sign: String?, showsGlobe: Bool) -> KeyLayout {
        let width = columns / 3
        var rows = ["123", "456", "789"].map { digits in
            Row(keys: digits.map { (.character(String($0)), width) })
        }
        let corner = (showsGlobe ? [.globe] : []) + [sign.map(Key.character)].compactMap(\.self)
        rows.append(
            Row(
                keys: corner.map { ($0, width / CGFloat(corner.count)) } + [
                    (.character("0"), width), (.delete, width),
                ],
                indent: corner.isEmpty ? width : 0))
        var layout = KeyLayout(layer: nil, hasShapes: true, money: MoneySign(), rows: rows)
        layout.isPad = true
        layout.field = .digits(sign: sign)
        return layout
    }

    private init(layer: KeyLayer?, hasShapes: Bool, money: MoneySign, rows: [Row]) {
        (self.layer, self.hasShapes, self.money, self.rows) = (layer, hasShapes, money, rows)
    }

    /// Whether a key has a shape of its own. On the pad, delete and what stands below the 7 have none.
    public func hasShape(_ key: Key) -> Bool {
        guard isPad else { return hasShapes }
        if case .character(let text) = key { return text.allSatisfy(\.isWholeNumber) }
        return false
    }

    /// Whether the letter stands above the finger too. Not on the pad, whose keys are larger than a finger, and not for
    /// ".com", which would not fit.
    public func hasPopup(_ key: Key) -> Bool {
        if case .character(let text) = key { !isPad && text.count == 1 } else { false }
    }

    /// Whether holding this key makes the keys a trackpad. An address has no space bar, so its full stop does it there.
    public func isTrackpad(_ key: Key) -> Bool {
        key == .space || field == .address && layer == .letters && key == .character(".")
    }

    /// The full keyboard: three rows of characters, and a row with the space bar. For the emoji, only the row below
    /// them, with room for the groups between its two keys.
    ///
    /// - Parameters:
    ///   - money: what is on the key for it.
    ///   - field: decides about the last row.
    ///   - endings: what a held ".com" offers.
    public static func qwerty(
        _ layer: KeyLayer, showsGlobe: Bool, money: MoneySign = MoneySign(), field: FieldKind = .text,
        endings: WebEndings = WebEndings()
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
        let rows = [
            Row(keys: characters[0].map { (money.key(for: $0), 1) }),
            Row(keys: characters[1].map { (money.key(for: $0), 1) }),
            Row(
                keys: [(left, 1.5)] + third.map { (money.key(for: $0), width) } + [(.delete, 1.5)],
                hasEdgeGaps: true),
            Row(keys: bottom(of: layer, in: field, showsGlobe: showsGlobe), fills: true),
        ]
        var layout = KeyLayout(layer: layer, hasShapes: true, money: money, rows: rows)
        layout.field = field
        layout.endings = endings
        return layout
    }

    /// The last row, with the widths of Apple's keyboard. A key without a width shares what the others leave.
    private static func bottom(
        of layer: KeyLayer, in field: FieldKind, showsGlobe: Bool
    ) -> [(key: Key, width: CGFloat)] {
        let other = Key.layer(layer == .letters ? .numbers : .letters)
        var left: [(key: Key, width: CGFloat)] = showsGlobe ? [(.globe, bottomWidth)] : []
        if field.hasEmoji {
            left += [(other, bottomWidth), (.layer(.emoji), bottomWidth)]
        } else {
            // Beside the globe it is as wide as ever.
            left.append((other, showsGlobe ? bottomWidth : enterWidth))
        }
        func character(_ text: String, _ width: CGFloat) -> (key: Key, width: CGFloat) {
            (.character(text), width)
        }
        switch (field, layer) {
        case (.webSearch, _): return left + [(.space, 0), character(".", 1), (.enter, 1.75)]
        case (.address, .letters):
            return left + [character(".", 0), character("/", 0), character(WebEndings.com, 0)]
                + [(.enter, enterWidth)]
        case (.mail, .letters):
            return left + [(.space, 0), character("@", bottomWidth), character(".", bottomWidth)]
                + [(.enter, enterWidth)]
        // Without Return, as on Apple's.
        case (.social, .letters):
            return left + [(.space, 0), character("@", bottomWidth), character("#", bottomWidth)]
        default: return left + [(.space, 0), (.enter, enterWidth)]
        }
    }

    /// The same keyboard with other keys.
    public func showing(_ layer: KeyLayer) -> KeyLayout {
        .qwerty(
            layer, showsGlobe: keys.contains(.globe), money: money, field: field, endings: endings)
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
        // The pad has sizes of its own.
        let (lineSpacing, margin, lift) = isPad ? (6, 2, 1) : (lineSpacing, margin, lift)
        let unit = (size.width - 2 * margin) / Self.columns
        let height = size.height / CGFloat(rows.count)
        var seen: Set<Key> = []
        return rows.enumerated().flatMap { index, row in
            let indent = row.indent * unit
            let (widths, gap) =
                row.fills ? Self.widths(of: row, unit: unit) : (row.keys.map { $0.width * unit }, 0)
            let y = CGFloat(index) * height
            var x = (size.width - widths.reduce(gap + indent, +)) / 2 + indent
            return row.keys.enumerated().map { position, item in
                let cell = CGRect(x: x, y: y, width: widths[position], height: height)
                x += widths[position] + (position == 0 ? gap : 0)
                // The first and last keys of a row also take the margin beside them.
                let left = position == 0 && indent == 0 ? 0 : cell.minX
                let right = position == row.keys.count - 1 ? size.width : cell.maxX
                var frame = cell.insetBy(dx: spacing / 2, dy: lineSpacing / 2).offsetBy(dx: 0, dy: -lift)
                if row.hasEdgeGaps, position == 0 || position == row.keys.count - 1 {
                    frame.size.width -= Self.edgeGap * unit
                    if position > 0 { frame.origin.x += Self.edgeGap * unit }
                }
                return Slot(
                    place: Place(item.key, isSecond: !seen.insert(item.key).inserted), frame: frame,
                    touchFrame: CGRect(x: left, y: y, width: right - left, height: height))
            }
        }
    }

    /// The widths of a row that goes from edge to edge, and the gap behind its first key.
    private static func widths(of row: Row, unit: CGFloat) -> (widths: [CGFloat], gap: CGFloat) {
        var widths = row.keys.map { max($0.width * unit, fingerWidth) }
        let sharing = row.keys.indices.filter { row.keys[$0].width == 0 }
        for index in sharing { widths[index] = 0 }
        let rest = columns * unit - widths.reduce(0, +)
        guard !sharing.isEmpty else { return (widths, max(0, rest)) }
        // With a globe on a narrow phone, the other keys make room, as far as a finger allows.
        let wanted = sharing.reduce(0) {
            $0 + (row.keys[$1].key == .space ? max(spaceWidth * unit, fingerWidth) : fingerWidth)
        }
        let spare = widths.reduce(0) { $0 + max(0, $1 - fingerWidth) }
        let missing = min(max(0, wanted - rest), spare)
        if missing > 0 {
            widths = widths.map { $0 > fingerWidth ? $0 - ($0 - fingerWidth) * missing / spare : $0 }
        }
        for index in sharing { widths[index] = max(0, rest + missing) / CGFloat(sharing.count) }
        return (widths, 0)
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
            // second is the plain I, which has a place of its own. Nobody writes ".COM".
            self == .off || character.count > 1 || ["ß", "ı"].contains(character)
                ? character : character.uppercased()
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
        let old = known(before, at: time)
        previous = old
        lastKey = time
        lastTap = nil
        isChosen = false
        press?.hasTyped = true
        place = Place(before: old.map { $0.dropLast(deleted) + text }, field: place?.field)
        follow(capitals)
    }

    /// The text before the cursor. In fast typing iOS still shows the one from before the last key, and that key counts.
    ///
    /// - Parameter before: what iOS shows.
    public func known(_ before: String?, at time: TimeInterval) -> String? {
        let isLate = before == nil || isSettling(at: time) && before == previous
        return isLate ? place?.before ?? before : before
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

    /// Whether a repeat deletes a whole word. `tick` counts from 1.
    public static func isWord(tick: Int) -> Bool { tick > charactersBeforeWords }

    /// How many characters to delete on a repeat. `tick` counts from 1.
    public static func count(tick: Int, before context: String?) -> Int {
        guard isWord(tick: tick), let context, !context.isEmpty else { return 1 }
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
    private static let marksBetweenWords: Set<Character> = [
        "-", SmartPunctuation.enDash, SmartPunctuation.emDash, "/", ".", "_",
    ]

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
