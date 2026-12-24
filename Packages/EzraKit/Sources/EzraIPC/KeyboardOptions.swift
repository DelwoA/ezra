import Foundation

/// What the user chooses in the app and the keyboard follows.
public struct KeyboardOptions: Equatable, Sendable {
    public enum HapticStrength: String, Codable, CaseIterable, Sendable {
        case subtle
        case standard
        case crisp
    }

    public var hapticsEnabled: Bool
    public var hapticStrength: HapticStrength
    /// Whether the keyboard offers its hidden test.
    public var showsKeyboardTest: Bool
    /// Whether the keys stand in two halves while the phone is on its side.
    public var splitsKeys: Bool
    /// Nil until the user chooses, and while the app cannot read that choice.
    public var clipboard: ClipboardOptions?

    public init(
        hapticsEnabled: Bool = true, hapticStrength: HapticStrength = .standard,
        showsKeyboardTest: Bool = false, splitsKeys: Bool = true, clipboard: ClipboardOptions? = nil
    ) {
        self.hapticsEnabled = hapticsEnabled
        self.hapticStrength = hapticStrength
        self.showsKeyboardTest = showsKeyboardTest
        self.splitsKeys = splitsKeys
        self.clipboard = clipboard
    }
}

/// What the app says about the clipboard history.
///
/// Where this is nil, the app has not said anything: the keyboard keeps nothing new, and nobody erases anything
/// before its time.
public struct ClipboardOptions: Codable, Equatable, Sendable {
    public let isOn: Bool
    /// The history that counts. Everything from an older generation is to be erased.
    public let generation: ClipboardStamp

    /// Call each time the user switches the history on or off, and for Clear all. Each of them starts a new
    /// generation and so retires what was kept until then. Not public, because the app has to go through
    /// `ClipboardHost`, which also tells the keyboard and erases.
    init(isOn: Bool, after previous: ClipboardOptions?, now: Date) {
        self.isOn = isOn
        generation = ClipboardStamp(after: previous?.generation, now: now)
    }
}
