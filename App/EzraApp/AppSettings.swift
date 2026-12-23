import EzraIPC
import Foundation
import Observation

/// How long the microphone stays ready after a dictation.
enum SessionTimeout: Int, CaseIterable, Identifiable {
    case off = 0
    case fiveMinutes = 5
    case fifteenMinutes = 15
    case oneHour = 60

    var id: Int { rawValue }
    var duration: Duration { .seconds(rawValue * 60) }

    var title: LocalizedStringResource {
        switch self {
        case .off: "Off"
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
        static let defaultMode = "dictationMode"
        static let removesFillers = "removesFillers"
        static let sessionTimeout = "sessionTimeoutMinutes"
        static let haptics = "hapticsEnabled"
    }

    @ObservationIgnored private let defaults: UserDefaults

    var activeModelID: String? { didSet { defaults.set(activeModelID, forKey: Key.activeModel) } }
    /// The keyboard starts with this mode. The user can switch it there.
    var defaultMode: DictationMode { didSet { defaults.set(defaultMode.rawValue, forKey: Key.defaultMode) } }
    /// Applies to Prompt mode. Dictation mode always keeps the wording.
    var removesFillers: Bool { didSet { defaults.set(removesFillers, forKey: Key.removesFillers) } }
    var sessionTimeout: SessionTimeout {
        didSet { defaults.set(sessionTimeout.rawValue, forKey: Key.sessionTimeout) }
    }
    var hapticsEnabled: Bool { didSet { defaults.set(hapticsEnabled, forKey: Key.haptics) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        activeModelID = defaults.string(forKey: Key.activeModel)
        defaultMode = Self.defaultMode(in: defaults)
        removesFillers = Self.isOn(Key.removesFillers, in: defaults)
        sessionTimeout = Self.sessionTimeout(in: defaults)
        hapticsEnabled = Self.isOn(Key.haptics, in: defaults)
    }

    /// Reads the saved choices again. Needed if the app started before the first unlock after a restart: iOS
    /// then answers as if nothing had been saved.
    func reload() {
        activeModelID = defaults.string(forKey: Key.activeModel)
        defaultMode = Self.defaultMode(in: defaults)
        removesFillers = Self.isOn(Key.removesFillers, in: defaults)
        sessionTimeout = Self.sessionTimeout(in: defaults)
        hapticsEnabled = Self.isOn(Key.haptics, in: defaults)
    }

    private static func defaultMode(in defaults: UserDefaults) -> DictationMode {
        defaults.string(forKey: Key.defaultMode).flatMap(DictationMode.init) ?? .prompt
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
