import Foundation

/// What to tap in the Settings app, for the iOS version in use. The only place that knows.
///
/// The words are iOS's own. scripts/update-strings.sh copies them into the app's string catalog, which is why
/// they name the main bundle.
public struct SettingsGuide: Equatable, Sendable {
    public enum Goal: String, Sendable {
        case keyboard
        case fullAccess
        case microphone
        /// iOS stops asking before the keyboard reads something that was copied in another app.
        case paste
    }

    public struct Tap: Equatable, Sendable {
        /// Where it is, for the moving picture.
        public enum Target: Equatable, Sendable {
            case keyboardsRow
            case keyboardSwitch
            case fullAccessSwitch
            case allowButton
            case microphoneSwitch
            /// iOS shows it only after it has asked once.
            case pasteRow
            /// Back to the app.
            case back
        }

        public let target: Target
        public let words: String
    }

    /// From the app's own page in Settings, where the button leads.
    public let taps: [Tap]
    /// The whole way in one sentence, for where there is no room for a list.
    public let inShort: String
    /// iOS does not always open the app's own page.
    public let wayToApp: String

    /// When a new iOS moves or renames something, add an entry for it. Later versions use it too.
    private static let entries: [(iOS: Int, guide: @Sendable (Goal, String) -> SettingsGuide)] = [
        // Checked for iOS 18, 26 and 27: Settings, Apps, the app, Keyboards.
        (18, appsPage)
    ]

    /// - Parameter version: the major version of iOS.
    public static func guide(to goal: Goal, appName: String, iOS version: Int) -> SettingsGuide {
        (entries.last { $0.iOS <= version } ?? entries[0]).guide(goal, appName)
    }

    @Sendable private static func appsPage(_ goal: Goal, _ app: String) -> SettingsGuide {
        let keyboards = Tap(
            target: .keyboardsRow, words: String(localized: "Tap Keyboards", bundle: .main))
        let fullAccess = [
            Tap(
                target: .fullAccessSwitch,
                words: String(localized: "Switch on Allow Full Access", bundle: .main)),
            Tap(target: .allowButton, words: String(localized: "Tap Allow", bundle: .main)),
        ]
        let taps: [Tap]
        let inShort: String
        switch goal {
        case .keyboard:
            let own = Tap(
                target: .keyboardSwitch, words: String(localized: "Switch on \(app)", bundle: .main))
            taps = [keyboards, own] + fullAccess
            inShort = String(
                localized: "In Settings: Apps, \(app), Keyboards, then switch on \(app).", bundle: .main)
        case .fullAccess:
            taps = [keyboards] + fullAccess
            inShort = String(
                localized: "In Settings: Apps, \(app), Keyboards, then switch on Allow Full Access.",
                bundle: .main)
        case .microphone:
            taps = [
                Tap(
                    target: .microphoneSwitch,
                    words: String(localized: "Switch on Microphone", bundle: .main))
            ]
            inShort = String(
                localized: "In Settings: Apps, \(app), then switch on Microphone.", bundle: .main)
        case .paste:
            taps = [
                Tap(
                    target: .pasteRow,
                    words: String(localized: "Tap Paste from Other Apps", bundle: .main)),
                Tap(target: .allowButton, words: String(localized: "Tap Allow", bundle: .main)),
            ]
            inShort = String(
                localized: "In Settings: Apps, \(app), Paste from Other Apps, then tap Allow.",
                bundle: .main)
        }
        return SettingsGuide(
            taps: taps + [Tap(target: .back, words: String(localized: "Come back to \(app)", bundle: .main))],
            inShort: inShort,
            wayToApp: String(
                localized: "If Settings opens on its first page, tap Apps, then \(app).", bundle: .main))
    }
}
