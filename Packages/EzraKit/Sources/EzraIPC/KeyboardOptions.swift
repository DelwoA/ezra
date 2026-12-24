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

    public init(
        hapticsEnabled: Bool = true, hapticStrength: HapticStrength = .standard,
        showsKeyboardTest: Bool = false
    ) {
        self.hapticsEnabled = hapticsEnabled
        self.hapticStrength = hapticStrength
        self.showsKeyboardTest = showsKeyboardTest
    }
}
