import EzraIPC
import Foundation
import Observation

/// How long the microphone stays ready after a dictation.
enum SessionTimeout: Int, CaseIterable, Identifiable {
    case off = 0
    case oneMinute = 1
    case threeMinutes = 3
    case fiveMinutes = 5
    case fifteenMinutes = 15
    case oneHour = 60

    var id: Int { rawValue }
    var duration: Duration { .seconds(rawValue * 60) }

    var title: LocalizedStringResource {
        switch self {
        case .off: "Off"
        case .oneMinute: "1 minute"
        case .threeMinutes: "3 minutes"
        case .fiveMinutes: "5 minutes"
        case .fifteenMinutes: "15 minutes"
        case .oneHour: "1 hour"
        }
    }
}

/// The user's choices, kept in the app's own defaults.
@Observable
final class AppSettings {
    private enum Key {
        static let activeModel = "activeModelID"
        static let removesFillers = "removesFillers"
        static let sessionTimeout = "sessionTimeoutMinutes"
        static let haptics = "hapticsEnabled"
        static let hapticStrength = "hapticStrength"
        static let appearance = "appearance"
        /// Written by earlier builds, and read by nobody now.
        static let unused = "dictationMode"
    }

    @ObservationIgnored private let defaults: UserDefaults

    var activeModelID: String? { didSet { defaults.set(activeModelID, forKey: Key.activeModel) } }
    var removesFillers: Bool { didSet { defaults.set(removesFillers, forKey: Key.removesFillers) } }
    var sessionTimeout: SessionTimeout {
        didSet { defaults.set(sessionTimeout.rawValue, forKey: Key.sessionTimeout) }
    }
    var hapticsEnabled: Bool { didSet { defaults.set(hapticsEnabled, forKey: Key.haptics) } }
    var hapticStrength: KeyboardOptions.HapticStrength {
        didSet { defaults.set(hapticStrength.rawValue, forKey: Key.hapticStrength) }
    }
    /// The colours of the app and the keyboard.
    var appearance: KeyboardOptions.Appearance {
        didSet { defaults.set(appearance.rawValue, forKey: Key.appearance) }
    }

    /// The choices that the keyboard follows too.
    var keyboardOptions: KeyboardOptions {
        KeyboardOptions(
            hapticsEnabled: hapticsEnabled, hapticStrength: hapticStrength, appearance: appearance)
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.removeObject(forKey: Key.unused)
        activeModelID = defaults.string(forKey: Key.activeModel)
        removesFillers = Self.isOn(Key.removesFillers, in: defaults)
        sessionTimeout = Self.sessionTimeout(in: defaults)
        hapticsEnabled = Self.isOn(Key.haptics, in: defaults)
        hapticStrength = Self.choice(Key.hapticStrength, in: defaults) ?? .standard
        appearance = Self.choice(Key.appearance, in: defaults) ?? .dark
    }

    /// Reads the saved choices again. Needed if the app started before the first unlock after a restart: iOS
    /// then answers as if nothing had been saved.
    func reload() {
        activeModelID = defaults.string(forKey: Key.activeModel)
        removesFillers = Self.isOn(Key.removesFillers, in: defaults)
        sessionTimeout = Self.sessionTimeout(in: defaults)
        hapticsEnabled = Self.isOn(Key.haptics, in: defaults)
        hapticStrength = Self.choice(Key.hapticStrength, in: defaults) ?? .standard
        appearance = Self.choice(Key.appearance, in: defaults) ?? .dark
    }

    private static func choice<Choice: RawRepresentable<String>>(
        _ key: String, in defaults: UserDefaults
    ) -> Choice? {
        defaults.string(forKey: key).flatMap { Choice(rawValue: $0) }
    }

    private static func sessionTimeout(in defaults: UserDefaults) -> SessionTimeout {
        // `object`, because a missing number would read as 0, which means Off.
        (defaults.object(forKey: Key.sessionTimeout) as? Int).flatMap(SessionTimeout.init) ?? .fifteenMinutes
    }

    /// These switches are on until the user turns them off.
    private static func isOn(_ key: String, in defaults: UserDefaults) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }
}
