import CoreGraphics
import Foundation

/// What the view of the keys does after a finger did something.
public enum FingerStep: Equatable, Sendable {
    /// The feedback for a key. Always before the text changes.
    case feel(Key)
    /// What a key does.
    case type(Key)
    /// The finger that landed on shift has lifted. Not a tap if it had slid to a letter, or if iOS took it away.
    case liftShift(isTap: Bool)
    /// Delete is held, and repeats from now on.
    case startDeleting
    case stopDeleting
    /// A quick swipe to the left that started on delete.
    case deleteWord
    /// This key may be about to be held. `hasLanded` is false for a finger that slid here from another key.
    case waitForHold(Key, hasLanded: Bool)
    /// Another key is under a finger that slid.
    case showPressed
    /// By how many characters. Negative is to the left.
    case moveCursor(Int)
    /// The space bar is no trackpad any more.
    case endTrackpad
    /// The finger in the Row lifted.
    case letGoInRow
    /// iOS took the finger in the Row away. It chooses nothing.
    case closeRow
}

/// The fingers that are on the keys, and what each of them means: a key, delete, the trackpad or an item of the Row.
///
/// The view tells it what iOS reports, and does the steps that come back, in their order. The timers for a held key
/// are the view's. A finger is a touch of iOS there, and any name in a test, which can so put two on the keys.
///
/// To iOS, a drop of water on the screen is a finger like any other, and nothing says "wet". So no finger that only
/// rests may go on deleting while others type, or keep them from typing.
public struct Fingers<Finger: Hashable> {
    /// A finger that comes down on a key.
    public struct Landing {
        let finger: Finger
        let place: KeyLayout.Place
        let point: CGPoint
        let time: TimeInterval

        /// - Parameter time: in seconds, from a clock that never goes back.
        public init(
            _ finger: Finger, on place: KeyLayout.Place, at point: CGPoint, time: TimeInterval
        ) {
            self.finger = finger
            self.place = place
            self.point = point
            self.time = time
        }
    }

    /// A finger that is down, and the key it stands for.
    public struct Press {
        public let finger: Finger
        public fileprivate(set) var place: KeyLayout.Place
        fileprivate let start: CGPoint
        /// The key did what it does when the finger landed, and lifting it types nothing.
        public fileprivate(set) var hasActed = false
        public var key: Key { place.key }
    }

    public struct Trackpad {
        fileprivate let finger: Finger
        /// The space bar that is held.
        public let place: KeyLayout.Place
        fileprivate var cursor: SpaceCursor
    }

    /// Oldest first. At most one of them types when it lifts, because the next finger that lands types what it held.
    public private(set) var presses: [Press] = []
    /// While the space bar is a trackpad. Once it has moved the cursor, no other key reacts until its finger lifts.
    public private(set) var trackpad: Trackpad?
    /// The finger that opened the Row. What it does there is not decided here.
    public private(set) var rowFinger: Finger?
    /// The newest finger that landed on shift, until it lifts. Also while it slides to a letter.
    private var shiftFinger: Finger?
    /// The finger that holds delete, and how often that has repeated.
    private var deleting: (finger: Finger, ticks: Int)?

    private static var deleteWordDistance: CGFloat { 28 }

    public init() {}

    /// The finger that types its key when it lifts.
    public var typing: Press? { presses.last { !$0.hasActed } }

    // MARK: What iOS reports

    /// - Parameters:
    ///   - landings: all that iOS reports at once, in any order. Their times decide which letter comes first.
    ///   - chosenInRow: what the finger in the Row had chosen until now. In fast typing a letter can be held so long
    ///     that its Row opens. The next finger types it.
    public mutating func land(_ landings: [Landing], chosenInRow: Key? = nil) -> [FingerStep] {
        var steps: [FingerStep] = []
        var chosen = chosenInRow
        for landing in landings.sorted(by: { $0.time < $1.time }) {
            if let trackpad {
                // The trackpad needs one finger that moves. One that only rests there is a drop.
                guard !trackpad.cursor.hasMoved else { continue }
                self.trackpad = nil
                steps.append(.endTrackpad)
                steps += end(trackpad.finger)
            }
            let key = landing.place.key
            var held = presses.filter { !$0.hasActed }.map { (finger: $0.finger, key: Optional($0.key)) }
            if let rowFinger { held.append((rowFinger, chosen)) }
            chosen = nil
            rowFinger = nil
            presses.removeAll { !$0.hasActed }
            let endings = held.flatMap { end($0.finger) }
            presses.append(
                Press(
                    finger: landing.finger, place: landing.place, start: landing.point,
                    hasActed: !key.typesOnRelease))
            KeyLanding.land(
                on: key, held: held.compactMap(\.key), feel: { steps.append(.feel($0)) },
                type: { steps.append(.type($0)) }, endHeld: { steps += endings })
            if key == .shift { shiftFinger = landing.finger }
            if key == .delete {
                deleting = (landing.finger, 0)
                steps.append(.startDeleting)
            } else {
                // Nobody holds delete and types. What still rests there is a drop.
                steps += stopDeleting()
            }
            steps.append(.waitForHold(key, hasLanded: true))
        }
        return steps
    }

    /// - Parameter place: the key that is under the finger now.
    public mutating func move(
        _ finger: Finger, to point: CGPoint, on place: KeyLayout.Place?
    ) -> [FingerStep] {
        if trackpad?.finger == finger {
            let characters = trackpad?.cursor.move(to: point.x) ?? 0
            return characters == 0 ? [] : [.moveCursor(characters)]
        }
        guard let index = presses.firstIndex(where: { $0.finger == finger }) else { return [] }
        let press = presses[index]
        if let deleting, deleting.finger == finger, deleting.ticks == 0,
            point.x < press.start.x - Self.deleteWordDistance
        {
            return stopDeleting() + [.deleteWord]
        }
        guard let place, place != press.place else { return [] }
        if let deleting, deleting.finger == finger {
            // A swipe to the left also leaves the delete key, and is not over yet.
            return point.x < press.start.x && deleting.ticks == 0 ? [] : stopDeleting()
        }
        if press.hasActed {
            guard canSlide(finger, to: place.key),
                // A finger that only rolls a little on a tap is still on its key.
                hypot(point.x - press.start.x, point.y - press.start.y) >= HoldMenu.slideDistance
            else { return [] }
            presses[index].hasActed = false
        } else if isBack(finger, on: place.key) {
            // It means none of the letters it came across.
            presses[index].place = place
            presses[index].hasActed = true
            return [.showPressed]
        }
        // Sliding changes the letter. It never starts shift or delete.
        guard place.key.typesOnRelease else { return [] }
        presses[index].place = place
        // From one space bar to the other, the finger goes on as on one.
        return place.key == press.key
            ? [.showPressed] : [.showPressed, .waitForHold(place.key, hasLanded: false)]
    }

    public mutating func lift(_ finger: Finger) -> [FingerStep] {
        if trackpad?.finger == finger { return cancel(finger) }
        if rowFinger == finger {
            rowFinger = nil
            // What it has chosen, only the Row knows.
            return [.letGoInRow] + end(finger)
        }
        let typed = presses.first { $0.finger == finger && !$0.hasActed }?.key
        presses.removeAll { $0.finger == finger }
        if let typed { return [.type(typed)] + end(finger) }
        let steps = deleting?.finger == finger ? stopDeleting() : []
        return steps + liftShift(finger, isTap: true)
    }

    /// iOS took this finger away. It types nothing, and the others go on.
    public mutating func cancel(_ finger: Finger) -> [FingerStep] {
        if trackpad?.finger == finger {
            trackpad = nil
            return [.endTrackpad] + end(finger)
        }
        if rowFinger == finger {
            rowFinger = nil
            return [.closeRow] + end(finger)
        }
        let wasTyping = presses.contains { $0.finger == finger && !$0.hasActed }
        presses.removeAll { $0.finger == finger }
        if wasTyping { return end(finger) }
        // Not if another finger holds delete by now.
        let steps = deleting?.finger == finger ? stopDeleting() : []
        return steps + liftShift(finger, isTap: false)
    }

    // MARK: Shift under a finger

    /// From shift, a finger slides to a letter.
    private func canSlide(_ finger: Finger, to key: Key) -> Bool {
        guard shiftFinger == finger, case .character = key else { return false }
        return true
    }

    /// Whether a finger has slid back to where it landed.
    private func isBack(_ finger: Finger, on key: Key) -> Bool { shiftFinger == finger && key == .shift }

    /// A finger lifts that is still on shift.
    private mutating func liftShift(_ finger: Finger, isTap: Bool) -> [FingerStep] {
        guard shiftFinger == finger else { return [] }
        shiftFinger = nil
        return [.liftShift(isTap: isTap)]
    }

    /// A finger is done that had to type, in the Row or on a key. If it had slid there from shift, that ends with it.
    private mutating func end(_ finger: Finger) -> [FingerStep] { liftShift(finger, isTap: false) }

    // MARK: What the view's timers report

    /// The space bar was held long enough. Its finger types no space when it lifts.
    ///
    /// - Parameter x: where the finger is now.
    public mutating func startTrackpad(at x: CGFloat) {
        guard let press = typing, press.key == .space else { return }
        trackpad = Trackpad(finger: press.finger, place: press.place, cursor: SpaceCursor(at: x))
        presses = []
    }

    /// A key was held long enough. From here on the Row decides what its finger types.
    public mutating func moveToRow() {
        guard let press = typing else { return }
        presses.removeAll { $0.finger == press.finger }
        rowFinger = press.finger
    }

    /// Returns the number of this repeat, starting at 1. Nil if delete is not held any more.
    public mutating func repeatDelete() -> Int? {
        deleting?.ticks += 1
        return deleting?.ticks
    }

    /// The Row closes under its finger, because the keys change or move. The finger goes on as one on a key.
    ///
    /// - Parameter key: what it had chosen. With nil, the finger means nothing any more.
    public mutating func leaveRow(for key: Key?, at point: CGPoint) {
        guard let finger = rowFinger else { return }
        rowFinger = nil
        if let key { presses.append(Press(finger: finger, place: .init(key), start: point)) }
    }

    /// Also for text that goes in without a key, as with "Insert": the drop on delete would take it away again. For good,
    /// so the resting finger takes no word either when it moves away.
    public mutating func stopDeleting() -> [FingerStep] {
        guard deleting != nil else { return [] }
        deleting = nil
        return [.stopDeleting]
    }
}
