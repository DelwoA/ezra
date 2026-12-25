/// What the finger feels for each thing that happens in the keyboard. The keyboard only plays what this returns.
///
/// What Apple's keyboard also has feels as it does there, and where Apple's is still, there is no event. Its taps are
/// the patterns that iOS plays for its own keys, and `docs/UX_AND_QOL.md` says where the numbers are from.
///
/// Haptics alone. The click of a key follows the user's own setting in iOS.
public struct KeyboardFeedback: Equatable, Sendable {
    public enum Event: CaseIterable, Sendable {
        /// A key that types a character lands under the finger, or an emoji, a suggested word or a group of emoji.
        case letter
        case space
        /// Shift, 123, return and the globe, and every small button without a feel of its own.
        case functionKey
        case delete
        /// A held delete key removes a character again.
        case deleteRepeat
        /// A held delete key, or a swipe on it, removes a whole word.
        case deleteWord
        /// The held space bar is a trackpad now.
        case trackpad
        /// The held microphone records, or lifting the finger now cancels.
        case threshold
        /// A held key opened a menu above the finger.
        case menuOpened
        /// The finger is on another item, or on the symbol of another group of emoji.
        case menuItem
        /// The microphone button, before anything is recorded.
        case recordingStart
        /// The check mark, or lifting the finger that held the microphone.
        case recordingDone
        case cancel
        case undo
        case inserted
        /// A card of the clipboard was tapped, and its text is in the field. Not when the finger lands, because it may
        /// be about to scroll.
        case clipInserted
        /// All copies are gone.
        case clipsErased
        case failed
    }

    public enum Style: CaseIterable, Sendable {
        case medium
        case heavy
        case rigid
        case soft
    }

    /// One short tap, as Core Haptics describes it. Both are from 0 to 1.
    public struct Tap: Hashable, Sendable {
        public var intensity: Double
        /// From dull to crisp.
        public var sharpness: Double
    }

    public enum Haptic: Hashable, Sendable {
        case tap(Tap)
        /// `intensity` is from 0 to 1.
        case impact(Style, intensity: Double)
        case selection
        case success
        case error

        /// Nil for a tap, which does not come from UIKit.
        public var generator: Generator? {
            switch self {
            case .tap: nil
            case .impact(let style, _): .impact(style)
            case .selection: .selection
            case .success, .error: .notification
            }
        }
    }

    /// UIKit's. iOS lets each of these go idle within seconds, and an idle one answers late.
    public enum Generator: Hashable, Sendable {
        case impact(Style)
        case selection
        case notification
    }

    public var isEnabled: Bool
    /// Only for the keys, which are felt hundreds of times a day.
    public var strength: KeyboardOptions.HapticStrength

    public init(isEnabled: Bool = true, strength: KeyboardOptions.HapticStrength = .standard) {
        self.isEnabled = isEnabled
        self.strength = strength
    }

    /// Nil only while haptics are off.
    public func haptic(for event: Event) -> Haptic? {
        guard isEnabled else { return nil }
        switch event {
        case .letter: return key(intensity: 0.51, sharpness: 0.31)
        case .space: return key(intensity: 0.43, sharpness: 0.64)
        case .functionKey: return key(intensity: 0.49, sharpness: 0.229)
        case .delete: return key(intensity: 0.45, sharpness: 0.313)
        case .deleteRepeat: return key(intensity: 0.35, sharpness: 0.313)
        case .deleteWord: return key(intensity: 0.4, sharpness: 0.313)
        // Apple plays the feel of a link that opens its preview, which has no public name. This is the nearest.
        case .trackpad: return .impact(.medium, intensity: 0.8)
        case .menuOpened, .menuItem: return .selection
        case .threshold, .recordingDone: return .impact(.rigid, intensity: 1)
        case .recordingStart: return .impact(.heavy, intensity: 1)
        case .cancel: return .impact(.soft, intensity: 1)
        case .undo: return .impact(.soft, intensity: 0.7)
        case .inserted: return .success
        case .clipInserted: return .impact(.medium, intensity: 1)
        case .clipsErased: return .impact(.rigid, intensity: 0.8)
        case .failed: return .error
        }
    }

    /// Every tap that a key can play now, so that the first of each is not late.
    public var taps: Set<Tap> {
        Set(
            Event.allCases.compactMap {
                guard case .tap(let tap) = haptic(for: $0) else { return nil }
                return tap
            })
    }

    /// The generators to wake now, so that whatever comes next is not late.
    ///
    /// - Parameter event: what was just played. Nil when the keyboard has appeared.
    public func generatorsToPrepare(after event: Event?) -> Set<Generator> {
        // An event can also come twice in a row.
        let next = [event].compactMap(\.self) + Self.likelyEvents(after: event)
        return Set(next.compactMap { haptic(for: $0)?.generator })
    }

    private static func likelyEvents(after event: Event?) -> [Event] {
        switch event {
        case nil: [.recordingStart]
        // Holding it can open a menu, and a finger can slide along the groups of emoji.
        case .letter: [.menuOpened, .menuItem, .recordingStart]
        // It may also have opened the clipboard.
        case .functionKey: [.menuOpened, .menuItem, .recordingStart, .clipInserted, .clipsErased]
        case .space: [.trackpad, .recordingStart]
        case .delete, .deleteRepeat, .deleteWord: [.recordingStart]
        case .trackpad: []
        case .threshold: [.recordingDone, .cancel]
        case .menuOpened, .menuItem: [.menuItem, .recordingStart]
        case .recordingStart: [.threshold, .recordingDone, .cancel, .failed]
        case .recordingDone: [.inserted, .failed]
        case .cancel, .failed, .clipInserted, .clipsErased: [.recordingStart]
        case .undo: [.failed, .recordingStart]
        case .inserted: [.undo, .recordingStart]
        }
    }

    /// - Parameter intensity: Apple's, which is the standard here.
    private func key(intensity: Double, sharpness: Double) -> Haptic {
        let share =
            switch strength {
            case .subtle: 0.7
            case .standard: 1.0
            case .crisp: 1.4
            }
        return .tap(Tap(intensity: intensity * share, sharpness: sharpness))
    }
}
