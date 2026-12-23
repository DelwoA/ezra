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
        static let mode = "dictationMode"
        static let sessionTimeout = "sessionTimeoutMinutes"
        static let haptics = "hapticsEnabled"
    }

    @ObservationIgnored private let defaults: UserDefaults

    var activeModelID: String? { didSet { defaults.set(activeModelID, forKey: Key.activeModel) } }
    var mode: DictationMode { didSet { defaults.set(mode.rawValue, forKey: Key.mode) } }
    var sessionTimeout: SessionTimeout {
        didSet { defaults.set(sessionTimeout.rawValue, forKey: Key.sessionTimeout) }
    }
    var hapticsEnabled: Bool { didSet { defaults.set(hapticsEnabled, forKey: Key.haptics) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        activeModelID = defaults.string(forKey: Key.activeModel)
        mode = defaults.string(forKey: Key.mode).flatMap(DictationMode.init) ?? .prompt
        // `object`, because a missing number would read as 0, which means Off.
        sessionTimeout =
            (defaults.object(forKey: Key.sessionTimeout) as? Int).flatMap(SessionTimeout.init)
            ?? .fifteenMinutes
        hapticsEnabled = defaults.object(forKey: Key.haptics) as? Bool ?? true
    }
}
