/// What the finger feels for each thing that happens in the keyboard. The keyboard only plays what this returns.
///
/// Haptics alone. The click of a key follows the user's own setting in iOS.
public struct KeyboardFeedback: Equatable, Sendable {
    public enum Event: CaseIterable, Sendable {
        /// A key that types a character lands under the finger.
        case letter
        /// Shift, 123, space, return and the globe, and every small button without a feel of its own.
        case functionKey
        case delete
        /// A held delete key removes something again.
        case deleteRepeat
        /// Holding or sliding has just changed what the finger does: the space bar is a trackpad, a word is
        /// deleted, the held microphone records, or lifting the finger now cancels.
        case threshold
        case cursorStep
        /// A held key opened a menu above the finger.
        case menuOpened
        /// The finger is on another item, or on the symbol of another group of emoji.
        case menuItem
        /// Letting go chose an item.
        case menuChosen
        /// Letting go beside every item chose nothing.
        case menuCancelled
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
        case light
        case medium
        case heavy
        case rigid
        case soft
    }

    public enum Haptic: Hashable, Sendable {
        /// `intensity` is from 0 to 1.
        case impact(Style, intensity: Double)
        case selection
        case success
        case error

        public var generator: Generator {
            switch self {
            case .impact(let style, _): .impact(style)
            case .selection: .selection
            case .success, .error: .notification
            }
        }
    }

    /// iOS lets each of these go idle within seconds, and an idle one answers late.
    public enum Generator: Hashable, Sendable {
        case impact(Style)
        case selection
        case notification
    }

    public var isEnabled: Bool
    /// Only for the keys and the menus they open, which are felt hundreds of times a day.
    public var strength: KeyboardOptions.HapticStrength

    public init(isEnabled: Bool = true, strength: KeyboardOptions.HapticStrength = .standard) {
        self.isEnabled = isEnabled
        self.strength = strength
    }

    /// Nil only while haptics are off.
    public func haptic(for event: Event) -> Haptic? {
        guard isEnabled else { return nil }
        switch event {
        case .letter: return key(.rigid, subtle: 0.6, standard: 0.8, crisp: 1)
        case .functionKey: return key(.medium, subtle: 0.6, standard: 0.8, crisp: 1)
        // Never full, because that is the microphone.
        case .delete: return key(.heavy, subtle: 0.5, standard: 0.65, crisp: 0.8)
        // Eleven times a second, so it is lighter than the press that started it.
        case .deleteRepeat: return key(.light, subtle: 0.6, standard: 0.8, crisp: 1)
        case .threshold, .recordingDone: return .impact(.rigid, intensity: 1)
        case .cursorStep, .menuItem: return .selection
        // Each is of a kind that no letter and no function key has, because the finger has just felt one of those.
        case .menuOpened: return key(.heavy, subtle: 0.6, standard: 0.8, crisp: 1)
        case .menuChosen: return key(.light, subtle: 0.8, standard: 0.9, crisp: 1)
        case .menuCancelled: return key(.soft, subtle: 0.5, standard: 0.65, crisp: 0.8)
        case .recordingStart: return .impact(.heavy, intensity: 1)
        case .cancel: return .impact(.soft, intensity: 1)
        case .undo: return .impact(.soft, intensity: 0.7)
        case .inserted: return .success
        case .clipInserted: return .impact(.medium, intensity: 1)
        case .clipsErased: return .impact(.rigid, intensity: 0.8)
        case .failed: return .error
        }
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
        case nil: [.letter, .functionKey, .delete, .recordingStart]
        // A menu that opens shares its generator with delete, so a quick key wakes no more than before.
        case .letter: [.functionKey, .delete]
        // The space bar can become a trackpad, and a finger can slide along the groups of emoji.
        case .functionKey: [.letter, .delete, .threshold, .menuItem]
        case .delete: [.deleteRepeat, .threshold, .letter]
        case .deleteRepeat: [.letter, .delete]
        case .threshold: [.cursorStep, .recordingDone, .cancel]
        case .cursorStep: [.letter]
        case .menuOpened, .menuItem: [.menuItem, .menuChosen, .menuCancelled]
        case .menuChosen, .menuCancelled: [.letter, .functionKey, .delete]
        case .recordingStart: [.threshold, .recordingDone, .cancel, .failed]
        case .recordingDone: [.inserted, .failed]
        case .cancel, .failed: [.letter, .functionKey, .recordingStart]
        case .undo: [.letter, .functionKey, .failed]
        case .inserted: [.letter, .functionKey, .undo]
        // The keys below the cards.
        case .clipInserted, .clipsErased: [.functionKey, .delete]
        }
    }

    private func key(_ style: Style, subtle: Double, standard: Double, crisp: Double) -> Haptic {
        switch strength {
        case .subtle: .impact(style, intensity: subtle)
        case .standard: .impact(style, intensity: standard)
        case .crisp: .impact(style, intensity: crisp)
        }
    }
}
