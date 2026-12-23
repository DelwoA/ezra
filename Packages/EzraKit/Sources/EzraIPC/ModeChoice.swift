/// The keyboard's mode. The latest choice counts, whether the user made it in the keyboard or as the default in
/// the app.
public struct ModeChoice: Equatable, Sendable {
    public private(set) var mode: DictationMode
    /// The app's default that was last taken over. Keep it with the mode: without it, the same default would
    /// replace the user's choice each time the keyboard starts.
    public private(set) var appDefault: DictationMode?

    public init(mode: DictationMode? = nil, appDefault: DictationMode? = nil) {
        self.mode = mode ?? .prompt
        self.appDefault = appDefault
    }

    public mutating func toggle() {
        mode = mode == .prompt ? .dictation : .prompt
    }

    /// `newDefault` is nil if the app has not said.
    public mutating func follow(appDefault newDefault: DictationMode?) {
        guard let newDefault, newDefault != appDefault else { return }
        appDefault = newDefault
        mode = newDefault
    }
}
