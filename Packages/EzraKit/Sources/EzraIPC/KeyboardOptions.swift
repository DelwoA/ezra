/// What the user chooses in the app and the keyboard follows.
public struct KeyboardOptions: Equatable, Sendable {
    public enum HapticStrength: String, Codable, CaseIterable, Sendable {
        case subtle
        case standard
        case crisp
    }

    public enum Appearance: String, Codable, CaseIterable, Sendable {
        case dark
        /// Follows the phone's light or dark mode.
        case system
        case light
    }

    public var hapticsEnabled: Bool
    public var hapticStrength: HapticStrength
    public var defaultMode: DictationMode
    public var appearance: Appearance

    public init(
        hapticsEnabled: Bool = true, hapticStrength: HapticStrength = .standard,
        defaultMode: DictationMode = .prompt, appearance: Appearance = .dark
    ) {
        self.hapticsEnabled = hapticsEnabled
        self.hapticStrength = hapticStrength
        self.defaultMode = defaultMode
        self.appearance = appearance
    }
}
