/// A button behind the "…" at the top of the clipboard.
public enum KeyboardShortcut: Equatable, Sendable {
    case page(AppPage)
    /// The hidden test of what iOS lets the keyboard do. It stays in the keyboard.
    case keyboardTest

    /// What the keyboard offers now. The "…" is there only if this is not empty.
    public static func offered(canOpenApp: Bool, showsKeyboardTest: Bool) -> [KeyboardShortcut] {
        (canOpenApp ? [.page(.customize), .page(.glossary)] : [])
            + (showsKeyboardTest ? [.keyboardTest] : [])
    }
}
