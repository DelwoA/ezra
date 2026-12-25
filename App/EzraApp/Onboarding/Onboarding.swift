import EzraIPC
import EzraSetup
import Foundation
import Observation
import UIKit

/// The first launch: the page it is on, and what the app has seen of its keyboard.
@Observable
final class Onboarding {
    private enum Key {
        static let page = "onboardingPage"
        static let silentAt = "keyboardSilentAt"
        static let removedAt = "keyboardRemovedAt"
        static let trip = "settingsTrip"
        static let knowsSavedSound = "knowsThatRecordingsAreSaved"
        static let knowsMemory = "knowsThatTheKeyboardLearns"
    }

    /// Nil until the saved page can be read. Right after a restart of the iPhone it cannot.
    private(set) var flow: SetupFlow? {
        didSet { if let flow { defaults.set(flow.saved, forKey: Key.page) } }
    }
    /// The words of a dictation arrived in the test field.
    private(set) var hasDictated = false
    private(set) var testKeyboard = TryStage.Keyboard.none
    /// The user went to Settings for the keyboard, and it is still not there.
    private(set) var cameBackWithoutKeyboard = false
    /// The test field should open the keyboard, which is how the app learns about Full Access.
    private(set) var wantsKeyboard = false
    /// The user knows the app from before it saved recordings, and has not read yet that it does. New users read it in
    /// the introduction.
    private(set) var owesSavedSoundNotice = false
    /// Nobody has told the user yet that the keyboard learns. That is on from the start, so new users read it too.
    private(set) var owesMemoryNotice = false
    #if DEBUG
        /// Stands in for the download, so that the whole flow can be walked without a network.
        @ObservationIgnored let pretendModel: PretendModel?
    #endif

    private var seen: KeyboardEvidence
    @ObservationIgnored private let keyboard: KeyboardLink
    @ObservationIgnored private let keyboardBundleID: String
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var check: Task<Void, Never>?

    init(keyboard: KeyboardLink, keyboardBundleID: String, defaults: UserDefaults = .standard) {
        self.keyboard = keyboard
        self.keyboardBundleID = keyboardBundleID
        self.defaults = defaults
        #if DEBUG
            pretendModel = Self.startsOver ? PretendModel() : nil
            if Self.startsOver {
                defaults.set(SetupPage.welcome.rawValue, forKey: Key.page)
                for key in [Key.silentAt, Key.removedAt, Key.trip] { defaults.removeObject(forKey: key) }
                for key in [Key.knowsSavedSound, Key.knowsMemory] { defaults.set(true, forKey: key) }
            } else if ProcessInfo.processInfo.arguments.contains("--demo") {
                // Everybody who only wants to see the app is through with it.
                defaults.set("finished", forKey: Key.page)
                for key in [Key.knowsSavedSound, Key.knowsMemory] { defaults.set(true, forKey: key) }
            }
        #endif
        seen = Self.savedEvidence(in: defaults)
    }

    #if DEBUG
        /// `--onboarding` next to `--demo` begins with the first page, and asks for the real microphone.
        static var startsOver: Bool { ProcessInfo.processInfo.arguments.contains("--onboarding") }
    #endif

    var evidence: KeyboardEvidence {
        var evidence = seen
        if case .lastSeen(let date) = keyboard.presence { evidence.reportedAt = date }
        return evidence
    }

    // MARK: Following the user

    /// Call when the saved data can be read for the first time.
    func start(_ facts: SetupFacts) {
        guard flow == nil else { return }
        let flow = SetupFlow(saved: defaults.string(forKey: Key.page), facts: facts)
        if flow.isFirstLaunch { defaults.set(true, forKey: Key.knowsSavedSound) }
        owesSavedSoundNotice = !defaults.bool(forKey: Key.knowsSavedSound)
        owesMemoryNotice = !defaults.bool(forKey: Key.knowsMemory)
        self.flow = flow
    }

    func readSavedSoundNotice() {
        defaults.set(true, forKey: Key.knowsSavedSound)
        owesSavedSoundNotice = false
    }

    func readMemoryNotice() {
        defaults.set(true, forKey: Key.knowsMemory)
        owesMemoryNotice = false
    }

    /// Reads again what was saved. Needed if the app started before the first unlock after a restart.
    func reload() {
        seen = Self.savedEvidence(in: defaults)
    }

    /// Why the user is in Settings. It is saved, because iOS ends the app when Full Access or the microphone changes.
    private var trip: SettingsGuide.Goal? {
        get { defaults.string(forKey: Key.trip).flatMap(SettingsGuide.Goal.init) }
        set { defaults.set(newValue?.rawValue, forKey: Key.trip) }
    }

    /// Call when the app comes to the screen. The user may have been in Settings, with or without our button.
    func comeBack() {
        seen.update(isListed: ActiveKeyboards.contain(keyboardBundleID), now: .now)
        save()
        // Without a trip, the user only looked at something else for a moment.
        if trip == .keyboard || evidence.isAdded { cameBackWithoutKeyboard = !evidence.isAdded }
        if trip == .keyboard || trip == .fullAccess, evidence.isAdded {
            wantsKeyboard = true
            // The keyboard may still be on screen.
            testKeyboardChanged()
            expectReport()
        }
        trip = nil
    }

    func goOn(_ facts: SetupFacts) {
        flow?.goOn(facts)
        cameBackWithoutKeyboard = false
        wantsKeyboard = false
    }

    func goBack() {
        flow?.goBack()
        cameBackWithoutKeyboard = false
    }

    func open(_ page: SetupPage) { flow?.open(page) }

    /// For someone who is set up and wants to see the introduction again, or for the first time.
    func startAgain() {
        hasDictated = false
        testKeyboard = .none
        cameBackWithoutKeyboard = false
        wantsKeyboard = false
        flow?.startAgain()
    }

    func endSecondLook() { flow?.endSecondLook() }

    func settle(_ facts: SetupFacts) { flow?.settle(facts) }

    /// Call just before the Settings app opens.
    func willOpenSettings(for goal: SettingsGuide.Goal) {
        trip = goal
        guard goal == .fullAccess else { return }
        seen.forgetSilence()
        save()
    }

    // MARK: The test field

    func keyboardOpens() { wantsKeyboard = false }

    func textArrived() { hasDictated = true }

    /// Call when a keyboard appears, changes or goes in the test field. If it is ours, it has to report in.
    func testKeyboardChanged() {
        let current = ActiveKeyboards.inFront(own: keyboardBundleID) ?? (hasJustReported ? .own : .other)
        // iOS tells the same thing several times, and the keyboard reports only once.
        guard current != testKeyboard else { return }
        testKeyboard = current
        expectReport()
    }

    private var hasJustReported: Bool {
        evidence.reportedAt.map { Date.now.timeIntervalSince($0) < KeyboardEvidence.patience } ?? false
    }

    /// Without a new marker in a few seconds, the keyboard has no Full Access.
    private func expectReport() {
        check?.cancel()
        guard testKeyboard == .own else { return }
        let start = Date.now
        check = Task {
            try? await Task.sleep(for: .seconds(KeyboardEvidence.patience))
            guard !Task.isCancelled else { return }
            keyboard.refreshPresence()
            // An unsigned build has no shared folder, and nothing to conclude.
            guard keyboard.presence != .noSharedFolder else { return }
            var evidence = evidence
            evidence.checkReport(since: start, now: .now)
            seen.silentAt = evidence.silentAt
            save()
        }
    }

    // MARK: Saving

    private func save() {
        defaults.set(seen.silentAt, forKey: Key.silentAt)
        defaults.set(seen.removedAt, forKey: Key.removedAt)
    }

    private static func savedEvidence(in defaults: UserDefaults) -> KeyboardEvidence {
        KeyboardEvidence(
            silentAt: defaults.object(forKey: Key.silentAt) as? Date,
            removedAt: defaults.object(forKey: Key.removedAt) as? Date)
    }
}
