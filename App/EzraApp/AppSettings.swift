import EzraAudio
import EzraIPC
import Foundation
import Observation

extension SessionTimeout {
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
        static let showsKeyboardTest = "showsKeyboardTest"
        static let splitsKeys = "splitsKeys"
        static let hasGraphiteKeys = "hasGraphiteKeys"
        static let hasSmartPunctuation = "hasSmartPunctuation"
        static let showsLiveWords = "showsLiveWords"
        static let clipboard = "clipboard"
        static let memory = "memory"
        /// Written by earlier builds, and read by nobody now.
        static let unused = ["dictationMode", "languageModelReport"]
    }

    @ObservationIgnored private let defaults: UserDefaults

    var activeModelID: String? { didSet { defaults.set(activeModelID, forKey: Key.activeModel) } }
    var removesFillers: Bool { didSet { defaults.set(removesFillers, forKey: Key.removesFillers) } }
    var sessionTimeout: SessionTimeout {
        didSet {
            // `reload` also sets this. Storing the default there would look like a choice, and a later change of
            // the default would not reach this user.
            guard sessionTimeout != oldValue else { return }
            defaults.set(sessionTimeout.rawValue, forKey: Key.sessionTimeout)
        }
    }
    var hapticsEnabled: Bool { didSet { defaults.set(hapticsEnabled, forKey: Key.haptics) } }
    var hapticStrength: KeyboardOptions.HapticStrength {
        didSet { defaults.set(hapticStrength.rawValue, forKey: Key.hapticStrength) }
    }
    enum Appearance: String {
        case dark
        /// Follows the phone's light or dark mode.
        case system
        case light
    }

    /// The colours of the app. The keyboard has those of the app it is used in.
    var appearance: Appearance {
        didSet { defaults.set(appearance.rawValue, forKey: Key.appearance) }
    }
    /// Off until the user turns it on.
    var showsKeyboardTest: Bool {
        didSet { defaults.set(showsKeyboardTest, forKey: Key.showsKeyboardTest) }
    }
    /// Whether the keyboard has its keys in two halves while the phone is on its side.
    var splitsKeys: Bool { didSet { defaults.set(splitsKeys, forKey: Key.splitsKeys) } }
    /// Off until the user turns it on. The keys are flat then.
    var hasGraphiteKeys: Bool { didSet { defaults.set(hasGraphiteKeys, forKey: Key.hasGraphiteKeys) } }
    /// Whether the keyboard types curly quotes, and a dash for two hyphens. iOS does not tell a keyboard what the user has
    /// chosen for its own in Settings.
    var hasSmartPunctuation: Bool {
        didSet { defaults.set(hasSmartPunctuation, forKey: Key.hasSmartPunctuation) }
    }
    /// Whether the keyboard shows the words while the user speaks. Read when a dictation starts.
    var showsLiveWords: Bool { didSet { defaults.set(showsLiveWords, forKey: Key.showsLiveWords) } }

    /// Whether the clipboard history is on. Nil until the user chooses, and while iOS cannot read the choice yet.
    ///
    /// Only `save` changes it, and it takes no nil. So a start of the app that finds nothing cannot delete the choice.
    private(set) var clipboard: ClipboardOptions?

    /// `ClipboardHost` calls this as the first of its steps. Do not call it alone: the keyboard would not know, and
    /// the old copies would stay.
    func save(_ clipboard: ClipboardOptions) {
        self.clipboard = clipboard
        // One value, so that "off" and the generation that it starts cannot be saved apart.
        guard let data = try? JSONEncoder().encode(clipboard) else { return }
        defaults.set(data, forKey: Key.clipboard)
    }

    /// What the user has chosen about learning. Nil until the app has come to the screen once, and while iOS cannot read
    /// it yet. Only `save` changes it, as above.
    private(set) var memory: MemoryOptions?

    /// `MemoryHost` calls this. Do not call it alone, for the same reasons.
    func save(_ memory: MemoryOptions) {
        self.memory = memory
        guard let data = try? JSONEncoder().encode(memory) else { return }
        defaults.set(data, forKey: Key.memory)
    }

    /// The choices that the keyboard follows too.
    var keyboardOptions: KeyboardOptions {
        KeyboardOptions(
            hapticsEnabled: hapticsEnabled, hapticStrength: hapticStrength,
            showsKeyboardTest: showsKeyboardTest, splitsKeys: splitsKeys, hasGraphiteKeys: hasGraphiteKeys,
            hasSmartPunctuation: hasSmartPunctuation, clipboard: clipboard, memory: memory)
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        for key in Key.unused { defaults.removeObject(forKey: key) }
        activeModelID = defaults.string(forKey: Key.activeModel)
        removesFillers = Self.isOn(Key.removesFillers, in: defaults)
        sessionTimeout = Self.sessionTimeout(in: defaults)
        hapticsEnabled = Self.isOn(Key.haptics, in: defaults)
        hapticStrength = Self.choice(Key.hapticStrength, in: defaults) ?? .standard
        appearance = Self.choice(Key.appearance, in: defaults) ?? .dark
        showsKeyboardTest = defaults.bool(forKey: Key.showsKeyboardTest)
        splitsKeys = Self.isOn(Key.splitsKeys, in: defaults)
        hasGraphiteKeys = defaults.bool(forKey: Key.hasGraphiteKeys)
        hasSmartPunctuation = Self.isOn(Key.hasSmartPunctuation, in: defaults)
        showsLiveWords = Self.isOn(Key.showsLiveWords, in: defaults)
        clipboard = Self.options(Key.clipboard, in: defaults)
        memory = Self.options(Key.memory, in: defaults)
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
        showsKeyboardTest = defaults.bool(forKey: Key.showsKeyboardTest)
        splitsKeys = Self.isOn(Key.splitsKeys, in: defaults)
        hasGraphiteKeys = defaults.bool(forKey: Key.hasGraphiteKeys)
        hasSmartPunctuation = Self.isOn(Key.hasSmartPunctuation, in: defaults)
        showsLiveWords = Self.isOn(Key.showsLiveWords, in: defaults)
        clipboard = Self.options(Key.clipboard, in: defaults)
        memory = Self.options(Key.memory, in: defaults)
    }

    private static func choice<Choice: RawRepresentable<String>>(
        _ key: String, in defaults: UserDefaults
    ) -> Choice? {
        defaults.string(forKey: key).flatMap { Choice(rawValue: $0) }
    }

    /// Nil also for a choice that this build cannot read. Then the one that the keyboard was told counts.
    private static func options<Options: Decodable>(_ key: String, in defaults: UserDefaults) -> Options? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Options.self, from: $0) }
    }

    private static func sessionTimeout(in defaults: UserDefaults) -> SessionTimeout {
        // `object`, because a missing number would read as 0, which means Off.
        SessionTimeout(storedMinutes: defaults.object(forKey: Key.sessionTimeout) as? Int)
    }

    /// These switches are on until the user turns them off.
    private static func isOn(_ key: String, in defaults: UserDefaults) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }
}
