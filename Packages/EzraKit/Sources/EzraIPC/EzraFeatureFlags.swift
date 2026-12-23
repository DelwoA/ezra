/// Switches that a release can flip without other code changes.
public enum EzraFeatureFlags {
    /// Lets the keyboard open the app when no session is running. When this is false, no code path opens the
    /// app, and the keyboard asks the user to open it instead.
    public static let coldHandoffEnabled = true
}
