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
    /// These keys come back, because 123, #+= or ABC was held and not tapped. `isDone` is false if nothing was meant to
    /// come of it, and then shift stays as it was before.
    case goBack(to: KeyLayer, isDone: Bool)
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
    /// A finger that comes down on the keys.
    public struct Landing {
        let finger: Finger
        let point: CGPoint
        let time: TimeInterval

        /// - Parameter time: in seconds, from a clock that never goes back.
        public init(_ finger: Finger, at point: CGPoint, time: TimeInterval) {
            self.finger = finger
            self.point = point
            self.time = time
        }
    }

    /// A finger that is down, and the key it stands for.
    public struct Press {
        public let finger: Finger
        public fileprivate(set) var place: KeyLayout.Place
        /// A slide counts from here.
        fileprivate var start: CGPoint
        /// The key did what it does when the finger landed, and lifting it types nothing.
        public fileprivate(set) var hasActed = false
        public var key: Key { place.key }
    }

    /// A finger that landed on 123, #+= or ABC.
    private struct LayerHold {
        let finger: Finger
        /// The keys that were there before.
        let back: KeyLayer
        /// It slid to a key, or another finger has typed meanwhile. So it is no tap, and the old keys come back.
        var isUsed = false
        /// It has lifted, but another finger still has to type. The keys never change under that one.
        var hasLifted = false
    }

    public struct Trackpad {
        fileprivate let finger: Finger
        /// The key that is held.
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
    private var layerHold: LayerHold?
    /// The finger that holds delete, and how often that has repeated.
    private var deleting: (finger: Finger, ticks: Int)?

    /// The keys that a space or Return leads back to from the numbers and symbols.
    public var home: KeyLayer

    private static var deleteWordDistance: CGFloat { 28 }

    public init(home: KeyLayer = .letters) { self.home = home }

    /// The keys that are there once this one has typed.
    private func layer(after key: Key?, on layer: KeyLayer) -> KeyLayer {
        key?.leadsToLetters == true && layer != .letters ? home : layer
    }

    /// The finger that types its key when it lifts.
    public var typing: Press? { presses.last { !$0.hasActed } }

    /// The finger that may be about to hold its key: the one that types, or one that still rests on 123.
    public var holdable: Press? {
        if let typing { return typing }
        guard let layerHold, !layerHold.isUsed else { return nil }
        return presses.last { $0.finger == layerHold.finger }
    }

    // MARK: What iOS reports

    /// - Parameters:
    ///   - landings: all that iOS reports at once, in any order. Their times decide which letter comes first.
    ///   - chosenInRow: what the finger in the Row had chosen until now. In fast typing a letter can be held so long
    ///     that its Row opens. The next finger types it.
    ///   - layer: the keys that are there. Nil below a panel, where ABC waits until the finger lifts.
    ///   - locate: finds the key at a point. Typing what the last finger held can bring other keys, and this one is meant
    ///     for those.
    public mutating func land(
        _ landings: [Landing], chosenInRow: Key? = nil, on layer: KeyLayer?,
        locate: (CGPoint, KeyLayer?) -> KeyLayout.Place?
    ) -> [FingerStep] {
        var steps: [FingerStep] = []
        var chosen = chosenInRow
        var layer = layer
        for landing in landings.sorted(by: { $0.time < $1.time }) {
            if let trackpad {
                // The trackpad needs one finger that moves. One that only rests there is a drop.
                guard !trackpad.cursor.hasMoved else { continue }
                self.trackpad = nil
                steps.append(.endTrackpad)
                steps += end(trackpad.finger, typing: nil)
            }
            var held = presses.filter { !$0.hasActed }.map { (finger: $0.finger, key: Optional($0.key)) }
            if let rowFinger { held.append((rowFinger, chosen)) }
            chosen = nil
            rowFinger = nil
            presses.removeAll { !$0.hasActed }
            var endings: [FingerStep] = []
            for (finger, key) in held {
                layer = layer.map { self.layer(after: key, on: $0) }
                endings += end(finger, typing: key)
            }
            for case .goBack(let back, _) in endings { layer = back }

            guard let place = locate(landing.point, layer) else { continue }
            let key = place.key
            let layerBefore = key.changesLayer ? layer : nil
            presses.append(
                Press(
                    finger: landing.finger, place: place, start: landing.point,
                    hasActed: !key.typesOnRelease || layerBefore != nil))
            // Before 123 changes the keys, because only the letters have a Row for it.
            if layerBefore != nil { endings.append(.waitForHold(key, hasLanded: true)) }
            KeyLanding.land(
                on: key, held: held.compactMap(\.key), actsAtOnce: !key.typesOnRelease || layerBefore != nil,
                feel: { steps.append(.feel($0)) }, type: { steps.append(.type($0)) },
                endHeld: { steps += endings })
            if case .layer(let next) = key, let layerBefore {
                layerHold = LayerHold(finger: landing.finger, back: layerBefore)
                layer = next
            }
            if key == .shift { shiftFinger = landing.finger }
            if key == .delete {
                deleting = (landing.finger, 0)
                steps.append(.startDeleting)
            } else {
                // Nobody holds delete and types. What still rests there is a drop.
                steps += stopDeleting()
            }
            if layerBefore == nil { steps.append(.waitForHold(key, hasLanded: true)) }
        }
        return steps
    }

    /// - Parameters:
    ///   - place: the key that is under the finger now.
    ///   - time: on the clock of the landings.
    public mutating func move(
        _ finger: Finger, to point: CGPoint, on place: KeyLayout.Place?, at time: TimeInterval
    ) -> [FingerStep] {
        if trackpad?.finger == finger {
            let characters = trackpad?.cursor.move(to: point.x, at: time) ?? 0
            return characters == 0 ? [] : [.moveCursor(characters)]
        }
        guard let index = presses.firstIndex(where: { $0.finger == finger }) else { return [] }
        let press = presses[index]
        if let deleting, deleting.finger == finger, deleting.ticks == 0,
            point.x < press.start.x - Self.deleteWordDistance
        {
            return stopDeleting() + [.deleteWord]
        }
        if press.hasActed, typing != nil || rowFinger != nil {
            // Only one finger at a time has a letter to type. A thumb that rolls meanwhile means nothing by it, also
            // when the other one has lifted.
            presses[index].start = point
            return []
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
            if layerHold?.finger == finger { layerHold?.isUsed = true }
        } else if isBack(finger, on: place.key) {
            // It means none of the keys it came across.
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
            return [.letGoInRow] + end(finger, typing: nil, isDone: true)
        }
        let typed = presses.first { $0.finger == finger && !$0.hasActed }?.key
        presses.removeAll { $0.finger == finger }
        if let typed { return [.type(typed)] + end(finger, typing: typed) }
        let steps = deleting?.finger == finger ? stopDeleting() : []
        return steps + lift(finger, isTap: true)
    }

    /// iOS took this finger away. It types nothing, and the others go on.
    public mutating func cancel(_ finger: Finger) -> [FingerStep] {
        if trackpad?.finger == finger {
            trackpad = nil
            return [.endTrackpad] + end(finger, typing: nil)
        }
        if rowFinger == finger {
            rowFinger = nil
            return [.closeRow] + end(finger, typing: nil)
        }
        let wasTyping = presses.contains { $0.finger == finger && !$0.hasActed }
        presses.removeAll { $0.finger == finger }
        if wasTyping { return end(finger, typing: nil) }
        // Not if another finger holds delete by now.
        let steps = deleting?.finger == finger ? stopDeleting() : []
        return steps + lift(finger, isTap: false)
    }

    // MARK: Shift and 123 under a finger

    /// From shift, a finger slides to a letter, and from 123 to every key that waits until it lifts.
    private func canSlide(_ finger: Finger, to key: Key) -> Bool {
        if shiftFinger == finger {
            if case .character = key { true } else { false }
        } else {
            layerHold?.finger == finger && key.typesOnRelease && !key.changesLayer
        }
    }

    /// Whether a finger has slid back to where it landed.
    private func isBack(_ finger: Finger, on key: Key) -> Bool {
        shiftFinger == finger && key == .shift || layerHold?.finger == finger && key.changesLayer
    }

    /// A finger lifts that is still on shift, or on 123.
    private mutating func lift(_ finger: Finger, isTap: Bool) -> [FingerStep] {
        if shiftFinger == finger {
            shiftFinger = nil
            return [.liftShift(isTap: isTap)]
        }
        guard let hold = layerHold, hold.finger == finger else { return [] }
        if isTap, !hold.isUsed {
            // The new keys stay.
            layerHold = nil
        } else if typing != nil || rowFinger != nil {
            layerHold?.isUsed = true
            layerHold?.hasLifted = true
        } else {
            layerHold = nil
            return [.goBack(to: hold.back, isDone: hold.isUsed)]
        }
        return []
    }

    /// A finger is done that had to type, in the Row or on a key. What it or another one had begun on shift or 123 may
    /// end with it.
    ///
    /// - Parameters:
    ///   - key: what it types. Nil for nothing.
    ///   - isDone: whether it may have typed.
    private mutating func end(_ finger: Finger, typing key: Key?, isDone: Bool? = nil) -> [FingerStep] {
        let isDone = isDone ?? (key != nil)
        var steps: [FingerStep] = []
        if shiftFinger == finger {
            shiftFinger = nil
            steps.append(.liftShift(isTap: false))
        }
        guard let hold = layerHold else { return steps }
        if case .layer = key {
            // It leads to other keys itself.
            layerHold = nil
        } else if hold.finger != finger, !hold.hasLifted, key?.leadsToLetters == true, home == .letters {
            // The letters are back already. Lifting 123 or #+= changes nothing any more.
            layerHold = nil
        } else if hold.finger == finger || hold.hasLifted {
            layerHold = nil
            steps.append(.goBack(to: layer(after: key, on: hold.back), isDone: isDone))
        } else if isDone {
            layerHold?.isUsed = true
        }
        return steps
    }

    // MARK: What the view's timers report

    /// The space bar was held long enough, or the key that stands in for it. Its finger types nothing when it lifts.
    ///
    /// - Parameters:
    ///   - x: where the finger is now.
    ///   - time: when iOS last reported it.
    public mutating func startTrackpad(at x: CGFloat, time: TimeInterval) {
        guard let press = typing else { return }
        trackpad = Trackpad(finger: press.finger, place: press.place, cursor: SpaceCursor(at: x, time: time))
        presses = []
    }

    /// A key was held long enough. From here on the Row decides what its finger types. Behind the Row of 123, the letters
    /// come back first.
    public mutating func moveToRow() -> [FingerStep] {
        guard let press = holdable else { return [] }
        presses.removeAll { $0.finger == press.finger }
        rowFinger = press.finger
        guard press.hasActed, let hold = layerHold else { return [] }
        layerHold = nil
        return [.goBack(to: hold.back, isDone: false)]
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
