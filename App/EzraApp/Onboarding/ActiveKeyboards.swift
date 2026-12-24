import EzraSetup
import UIKit

/// The keyboards the user has switched on, and the one below the cursor.
enum ActiveKeyboards {
    /// iOS puts the identifiers of all active keyboards among the defaults of every app. Apple does not document the
    /// key, so it may be missing one day, and then the keyboard's own marker has to do.
    private static var identifiers: [String]? { UserDefaults.standard.stringArray(forKey: "AppleKeyboards") }

    /// Whether the keyboard is switched on in Settings. Nil if iOS does not say.
    static func contain(_ bundleID: String) -> Bool? { identifiers?.contains(bundleID) }

    /// The keyboard of the text field that has the cursor. Nil if iOS does not say whose it is.
    static func inFront(own bundleID: String) -> TryStage.Keyboard? {
        let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
        guard let field = windows.compactMap(firstResponder).first else { return TryStage.Keyboard.none }
        // The emoji keyboard has no mode.
        guard let mode = field.textInputMode else { return .other }
        // The modes have no public name, but they come in the order of the identifiers.
        let modes = UITextInputMode.activeInputModes
        guard let index = modes.firstIndex(of: mode), let identifiers, identifiers.count == modes.count else {
            return nil
        }
        return identifiers[index] == bundleID ? .own : .other
    }

    /// A plain loop. `lazy.compactMap(firstResponder).first` asks twice about the view that has it, so the work doubled
    /// with each level, and one search held up the app for more than a second.
    private static func firstResponder(in view: UIView) -> UIView? {
        if view.isFirstResponder { return view }
        for subview in view.subviews {
            if let found = firstResponder(in: subview) { return found }
        }
        return nil
    }
}
