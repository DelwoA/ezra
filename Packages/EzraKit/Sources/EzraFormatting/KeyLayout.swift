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
        var hasEdgeGaps = false
    }

    private static let columns: CGFloat = 10
    /// The keys at both ends of the third row are drawn a little smaller than what reacts, which sets them
    /// apart from the letters.
    private static let edgeGap: CGFloat = 0.2
    /// Return, and what stands on the other side of the space bar, so that the space bar is in the middle.
    private static let bottomSide: CGFloat = 2.4
    /// Two keys beside the space bar need a little more: 44 points each on a screen of 320 points.
    private static let bottomPair: CGFloat = 1.375

    let layer: KeyLayer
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
        let other = Key.layer(layer == .letters ? .numbers : .letters)
        let rows = [
            Row(keys: characters[0].map { (.character(String($0)), 1) }),
            Row(keys: characters[1].map { (.character(String($0)), 1) }),
            Row(
                keys: [(left, 1.5)] + third.map { (.character(String($0)), width) } + [(.delete, 1.5)],
                hasEdgeGaps: true),
            Row(
                keys: (showsGlobe ? [(.globe, bottomPair), (other, bottomPair)] : [(other, bottomSide)])
                    + [(.space, 1), (.enter, bottomSide)],
                fills: true),
        ]
        return KeyLayout(layer: layer, rows: rows)
    }

    public var keys: [Key] { rows.flatMap { $0.keys.map(\.key) } }

    /// Places the keys in a view of this size. `margin` is on the left and the right, besides half a gap.
    public func slots(
        in size: CGSize, spacing: CGFloat = 6, lineSpacing: CGFloat = 10, margin: CGFloat = 0
    ) -> [Slot] {
        let unit = (size.width - 2 * margin) / Self.columns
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
                var frame = cell.insetBy(dx: spacing / 2, dy: lineSpacing / 2)
                if row.hasEdgeGaps, position == 0 || position == row.keys.count - 1 {
                    frame.size.width -= Self.edgeGap * unit
                    if position > 0 { frame.origin.x += Self.edgeGap * unit }
                }
                return Slot(
                    key: item.key, frame: frame,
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

        /// How a character looks on its key, and what it types.
        public func apply(to character: String) -> String {
            // Its capital would be two letters, and nobody expects those from one key.
            self == .off || character == "ß" ? character : character.uppercased()
        }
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
        let text = mode.apply(to: character)
        if mode == .nextLetter { mode = .off }
        return text
    }
}

/// How fast a held delete key works.
public enum DeleteRepeat {
    public static let delay: TimeInterval = 0.38
    public static let interval: TimeInterval = 0.09
    /// After this many characters, about 1.8 seconds, whole words go.
    static let charactersBeforeWords = 16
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

    /// With the spaces after it.
    private static func lastWordLength(in context: String) -> Int {
        let spaces = context.reversed().prefix(while: \.isWhitespace).count
        return spaces + context.reversed().dropFirst(spaces).prefix { !$0.isWhitespace }.count
    }
}
