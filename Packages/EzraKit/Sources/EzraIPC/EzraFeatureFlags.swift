/// Switches that a release can flip without other code changes.
public enum EzraFeatureFlags {
    /// The keyboard records and writes its dictations itself. The app is not needed for them, and nothing in the keyboard
    /// opens it. When this is false, the app does the work, as in builds before 8.
    public static let dictatesInKeyboard = true
    /// Lets the keyboard open the app when no session is running. When this is false, no code path opens the
    /// app, and the keyboard asks the user to open it instead.
    public static let coldHandoffEnabled = !dictatesInKeyboard
}
