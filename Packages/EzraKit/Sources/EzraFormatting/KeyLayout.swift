import CoreGraphics
import Foundation

public enum KeyLayer: Equatable, Sendable {
    case letters
    /// 123
    case numbers
    /// #+=
    case symbols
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
}

/// Which keys there are, and where. Sizes are in points.
public struct KeyLayout: Sendable {
    public struct Slot: Sendable {
        public let key: Key
        /// What is drawn.
        public let frame: CGRect
        /// What reacts to a touch. These cover the whole view, so there are no dead gaps between keys.
        public let touchFrame: CGRect
    }

    private struct Row {
        /// Widths are in units of one letter key. The row is centred.
        var keys: [(key: Key, width: CGFloat)]
        /// Gives all the space that is left to the space bar.
        var fills = false
    }

    private static let columns: CGFloat = 10

    private let rows: [Row]

    /// The full keyboard. Three rows of characters, and a row with the space bar.
    public static func qwerty(_ layer: KeyLayer, showsGlobe: Bool) -> KeyLayout {
        let characters: [String] =
            switch layer {
            case .letters: ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
            case .numbers: ["1234567890", "-/:;()$&@\"", ".,?!'"]
            case .symbols: ["[]{}#%^*+=", "_\\|~<>€£¥•", ".,?!'"]
            }
        let left: Key =
            switch layer {
            case .letters: .shift
            case .numbers: .layer(.symbols)
            case .symbols: .layer(.numbers)
            }
        let third = characters[2]
        // Five punctuation keys share the space of seven letters.
        let width = 7 / CGFloat(third.count)
        return KeyLayout(rows: [
            Row(keys: characters[0].map { (.character(String($0)), 1) }),
            Row(keys: characters[1].map { (.character(String($0)), 1) }),
            Row(
                keys: [(left, 1.5)] + third.map { (.character(String($0)), width) } + [(.delete, 1.5)]),
            bottomRow(
                [(.layer(layer == .letters ? .numbers : .letters), 1.5)], showsGlobe: showsGlobe),
        ])
    }

    /// The row under the microphone.
    public static func pad(showsGlobe: Bool) -> KeyLayout {
        var row = bottomRow(
            [(",", 1), (".", 1), ("?", 1)].map { (.character($0), $1) }, showsGlobe: showsGlobe)
        row.keys.insert((.delete, 1.5), at: row.keys.count - 1)
        return KeyLayout(rows: [row])
    }

    private static func bottomRow(_ first: [(Key, CGFloat)], showsGlobe: Bool) -> Row {
        Row(keys: (showsGlobe ? [(.globe, 1.25)] : []) + first + [(.space, 1), (.enter, 2)], fills: true)
    }

    public var keys: [Key] { rows.flatMap { $0.keys.map(\.key) } }

    /// Places the keys in a view of this size.
    public func slots(in size: CGSize, spacing: CGFloat = 6, lineSpacing: CGFloat = 10) -> [Slot] {
        let unit = size.width / Self.columns
        let height = size.height / CGFloat(rows.count)
        return rows.enumerated().flatMap { index, row in
            let used = row.keys.reduce(0) { $0 + $1.width }
            let extra = row.fills ? max(0, Self.columns - used) : 0
            let y = CGFloat(index) * height
            var x = (size.width - (used + extra) * unit) / 2
            return row.keys.enumerated().map { position, item in
                let width = (item.width + (item.key == .space ? extra : 0)) * unit
                let cell = CGRect(x: x, y: y, width: width, height: height)
                x += width
                // The first and last keys of a row also take the margin beside them.
                let left = position == 0 ? 0 : cell.minX
                let right = position == row.keys.count - 1 ? size.width : cell.maxX
                return Slot(
                    key: item.key, frame: cell.insetBy(dx: spacing / 2, dy: lineSpacing / 2),
                    touchFrame: CGRect(x: left, y: y, width: right - left, height: height))
            }
        }
    }
}

/// Shift: a tap makes the next letter a capital, and a double tap locks it.
public struct ShiftState: Equatable, Sendable {
    public enum Mode: Equatable, Sendable {
        case off
        case nextLetter
        case locked
    }

    static let doubleTapInterval: TimeInterval = 0.3

    public private(set) var mode = Mode.off
    private var lastTap: TimeInterval?

    public init() {}

    /// `time` is in seconds, from a clock that never goes back.
    public mutating func tap(at time: TimeInterval) {
        let isDoubleTap = lastTap.map { time - $0 <= Self.doubleTapInterval } ?? false
        switch mode {
        case .off: mode = .nextLetter
        case .nextLetter: mode = isDoubleTap ? .locked : .off
        case .locked: mode = .off
        }
        lastTap = time
    }

    /// Turns capitals on until the next tap. For VoiceOver, where two quick taps are not possible.
    public mutating func lock() {
        mode = .locked
        lastTap = nil
    }

    /// Returns what a character key types, and ends a single shift.
    public mutating func type(_ character: String) -> String {
        lastTap = nil
        let text = mode == .off ? character : character.uppercased()
        if mode == .nextLetter { mode = .off }
        return text
    }
}

/// How fast a held delete key works.
public enum DeleteRepeat {
    public static let delay: TimeInterval = 0.45
    public static let interval: TimeInterval = 0.09
    /// After this many characters, whole words go.
    static let charactersBeforeWords = 18
    /// Words are slower, so that the user can stop in time.
    static let ticksPerWord = 3

    /// How many characters to delete on a repeat. `tick` counts from 1.
    public static func count(tick: Int, before context: String?) -> Int {
        guard tick > charactersBeforeWords, let context, !context.isEmpty else { return 1 }
        guard (tick - charactersBeforeWords) % ticksPerWord == 1 else { return 0 }
        let word = context.reversed().drop(while: \.isWhitespace).prefix { !$0.isWhitespace }
        return max(1, context.reversed().prefix(while: \.isWhitespace).count + word.count)
    }
}
