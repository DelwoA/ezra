import EzraAudio
import EzraDictation
import EzraFormatting
import EzraIPC
import EzraInference
import EzraMemory
import EzraSetup
import EzraWhisperKit
import Foundation
import Observation
import SwiftUI
import UIKit

/// Everything that lives as long as the app.
@Observable
final class AppServices {
    let identity: AppIdentity
    let settings: AppSettings
    let library: ModelLibrary
    let session: SessionController
    let dictation: DictationController
    let glossary: GlossaryLibrary
    let keyboard: KeyboardLink
    /// What was learned, as the app shows it. In demo mode these are made-up entries, and dictations teach only them.
    let memory: MemoryLibrary
    let liveWordsTest: LiveWordsTest
    let onboarding: Onboarding
    /// iOS does not report a change, so this is read again whenever the app comes to the screen.
    private(set) var microphone = MicrophoneSource.permission
    /// The last change of the clipboard history could not be finished: the keyboard does not know, or copies are
    /// still there. The app tries again at each visit.
    private(set) var isClipboardUnfinished = false
    /// Nil if this build cannot reach the App Group.
    @ObservationIgnored private let clipboard: ClipboardHost?
    /// The speech models as the keyboard sees them. Nil if the app writes the dictations.
    @ObservationIgnored private let keyboardModels: KeyboardModels?
    /// What the keyboard uses. The same as `memory`, except in demo mode.
    @ObservationIgnored private let keyboardMemory: MemoryLibrary

    @ObservationIgnored private let preparedModels: PreparedModels
    /// False if iOS started the app while its files were still closed, as after a restart.
    @ObservationIgnored private var hasReadSavedData = UIApplication.shared.isProtectedDataAvailable
    /// False until the app has come to the screen.
    @ObservationIgnored private var hasVisited = false
    #if DEBUG
        /// See `Demo`.
        private static let demo = DemoDictation(arguments: ProcessInfo.processInfo.arguments)
        private static var isDemo: Bool { demo != nil }
    #endif

    init() throws {
        identity = try AppIdentity()
        settings = AppSettings()

        let support = URL.applicationSupportDirectory
        // An unsigned build has no App Group. Its glossary stays in the app's own folder.
        let shared = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: identity.appGroupID)
        glossary = GlossaryLibrary(
            store: GlossaryStore(url: (shared ?? support).appending(path: "glossary.json")))
        clipboard = ClipboardLocation.directory(appGroupID: identity.appGroupID).map(ClipboardHost.init)
        preparedModels = PreparedModels(
            caches: .cachesDirectory, bundleID: Bundle.main.bundleIdentifier ?? identity.bundleIDBase,
            record: support.appending(path: "PreparedModels/installation.txt"))
        preparedModels.removeThoseOfOldInstallations()
        let storage = try ModelStorage(root: support.appending(path: "Models"))
        let loadGuard = try ModelLoadGuard(
            directory: support.appending(path: "LoadGuard"), appBuild: AppVersion.build)
        try loadGuard.recoverAtLaunch()
        keyboardModels =
            EzraFeatureFlags.dictatesInKeyboard
            ? ModelLocation.directory(appGroupID: identity.appGroupID).map(KeyboardModels.init) : nil
        let engine: any SpeechEngine =
            if let keyboardModels {
                KeyboardSpeechEngine(copies: keyboardModels, engine: WhisperKitSpeechEngine())
            } else {
                WhisperKitSpeechEngine()
            }
        let catalog = try ModelCatalog.bundled()
        let downloader = ModelDownloader.background(
            root: storage.root, identifier: "\(identity.bundleIDBase).models")
        library = ModelLibrary(
            catalog: keyboardModels == nil ? catalog : catalog.english, device: .current, storage: storage,
            downloader: downloader, loadGuard: loadGuard, engine: engine, settings: settings)

        var source: any AudioSource = MicrophoneSource()
        var speech: any SpeechEngine = engine
        var needsMicrophone = true
        #if DEBUG
            if let demo = try Demo(arguments: ProcessInfo.processInfo.arguments) {
                source = demo.source
                speech = demo.engine ?? engine
                needsMicrophone = Onboarding.startsOver
            }
        #endif
        session = SessionController(microphone: source, timeout: settings.sessionTimeout.duration)
        liveWordsTest = LiveWordsTest(file: support.appending(path: "LiveWordsTest/last-dictation.json"))
        // Never in the App Group, where the keyboard could read them.
        let sounds = SoundFolder(support.appending(path: "Recordings"))
        dictation = DictationController(
            session: session, engine: speech, settings: settings, library: library, glossary: glossary,
            liveWordsTest: liveWordsTest, sounds: sounds, needsMicrophone: needsMicrophone)
        let vocabulary = try Vocabulary.bundled()
        keyboardMemory = MemoryLibrary(
            host: MemoryLocation.directory(appGroupID: identity.appGroupID).map(MemoryHost.init),
            vocabulary: vocabulary, leavesSpoken: EzraFeatureFlags.dictatesInKeyboard)
        #if DEBUG
            memory =
                Self.isDemo
                ? try .demo(in: .temporaryDirectory.appending(path: "DemoMemory"), vocabulary: vocabulary)
                : keyboardMemory
        #else
            memory = keyboardMemory
        #endif
        keyboard = KeyboardLink(
            identity: identity, dictation: dictation, microphone: session, sounds: sounds,
            learn: { [memory] in memory.learn($0) })

        onboarding = Onboarding(
            keyboard: keyboard,
            keyboardBundleID: Bundle.main.infoDictionary?["KeyboardBundleID"] as? String ?? "")
        session.onChange = { [weak keyboard] in keyboard?.publishSession() }
        keyboardMemory.connection = .init(
            saved: { [settings] in settings.memory },
            published: { [weak keyboard] in keyboard?.publishedMemory },
            save: { [settings] in settings.save($0) },
            publish: { [weak self] in
                // iOS can start the app in the background. It has not looked for its model then, so the keyboard would hear
                // that there is none. The files are read when the keyboard next appears, and the next visit publishes.
                guard let self, hasVisited else { return false }
                return publishStatus()
            },
            glossary: { [glossary] in glossary.isUnreadable ? nil : glossary.entries },
            saveGlossary: { [glossary] in try glossary.save($0) })

        let removed = RemovedLanguageModel(storage: storage, support: support, downloader: downloader)
        // After everything that the user waits for.
        Task(priority: .background) { [library, keyboardMemory] in
            // Its size was part of the figures on the Models page.
            if await removed.delete() { library.refresh() }
            keyboardMemory.removeForgotten()
        }
    }

    /// Call when the app comes to the screen, before anything uses the settings or the models.
    func readSavedDataIfNeeded() {
        glossary.retryIfUnreadable()
        guard !hasReadSavedData else { return }
        hasReadSavedData = true
        // Before the model is loaded. Left for the next launch, it would delete what this one prepares.
        preparedModels.removeThoseOfOldInstallations()
        settings.reload()
        onboarding.reload()
    }

    /// Call when the app comes to the screen, after everything else is up to date.
    func followSetup() {
        onboarding.comeBack()
        onboarding.start(setup)
        onboarding.settle(setup)
        // iOS ends the app when the user changes Full Access, in the middle of the first download. What was still
        // to come then waits for the app. On a second look the user may have paused it on purpose.
        guard onboarding.flow?.isSecondLook != true else { return }
        let isAfterDownloadPage = [.microphone, .keyboard, .tryIt, .done].contains(onboarding.flow?.page)
        if isAfterDownloadPage, modelStage == .missing(.stopped(message: nil)) { getModel() }
    }

    /// iOS is about to end the app, for example because the user swiped it away.
    func terminate() {
        session.end(.stopped)
        keyboard.terminate()
        SessionActivity.endAllBeforeTermination()
    }

    /// iOS asks the user once. After that it answers without asking.
    func requestMicrophone() async {
        if dictation.needsMicrophone { _ = await MicrophoneSource.requestPermission() }
        publishStatus()
    }

    /// Turns the microphone on without a dictation.
    func startSession() async {
        await requestMicrophone()
        if microphone == .granted { session.start() }
    }

    /// What to tap in Settings on this iPhone.
    func guide(to goal: SettingsGuide.Goal) -> SettingsGuide {
        .guide(
            to: goal, appName: identity.displayName,
            iOS: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
    }

    func openSettings(for goal: SettingsGuide.Goal, with openURL: OpenURLAction) {
        onboarding.willOpenSettings(for: goal)
        openURL(.appSettings)
    }

    /// Erases what was kept until now, and the history stays on.
    func clearClipboard() { changeClipboard(isOn: true, isClearAll: true) }

    /// Switches the clipboard history on or off. Erases what was kept until now.
    func changeClipboard(isOn: Bool, isClearAll: Bool = false) {
        guard let clipboard else { return }
        isClipboardUnfinished = !clipboard.change(
            isOn: isOn, after: settings.clipboard, isClearAll: isClearAll, now: .now,
            save: { settings.save($0) }, publish: { publishStatus() })
    }

    /// Changes how the copies look, or how long they stay. A shorter time erases at once what is older. Does nothing
    /// while the user has not chosen whether there is a history.
    func changeClipboard(
        layout: ClipboardOptions.Layout? = nil, lifetime: ClipboardOptions.Lifetime? = nil
    ) {
        guard let clipboard, let saved = settings.clipboard else { return }
        isClipboardUnfinished = !clipboard.change(
            saved, layout: layout, lifetime: lifetime, now: .now, save: { settings.save($0) },
            publish: { publishStatus() })
    }

    /// Call when the app comes to the screen, instead of `publishStatus`. Also erases the copies that are over their
    /// time, and finishes what the app could not do before, there and with what was learned.
    func publishStatusAndErase() {
        hasVisited = true
        guard let clipboard else {
            publishStatus()
            return
        }
        // Before anything is published, because that replaces what the keyboard was told last.
        let memory = keyboard.publishedMemory
        isClipboardUnfinished = !clipboard.visit(
            saved: settings.clipboard, published: keyboard.publishedClipboard, now: .now,
            save: { settings.save($0) },
            publish: {
                // Inside, so that both choices are up to date before the keyboard hears of either.
                var isPublished: Bool?
                keyboardMemory.visit(published: memory, now: .now) {
                    let isDone = publishStatus()
                    isPublished = isDone
                    return isDone
                }
                return isPublished ?? publishStatus()
            })
    }

    /// Tells the keyboard whether the app is set up, and which settings concern it. Returns false if the keyboard
    /// cannot know it yet.
    @discardableResult
    func publishStatus() -> Bool {
        microphone = dictation.needsMicrophone ? MicrophoneSource.permission : .granted
        let setup: StatusRecord.Setup =
            if microphone != .granted {
                .needsMicrophone
            } else if dictation.needsModel, !hasModelForDictation {
                .needsModel
            } else {
                .ready
            }
        var options = settings.keyboardOptions
        options.dictation = keyboardModel.map {
            DictationOptions(
                model: $0.id, removesFillers: settings.removesFillers, showsWords: settings.showsLiveWords)
        }
        #if DEBUG
            // The keyboard would learn the words of one UI test and offer them in the next.
            if Self.isDemo { options.memory = options.memory?.paused }
            if let demo = Self.demo {
                options.dictation = DictationOptions(
                    model: demo.model, removesFillers: settings.removesFillers,
                    showsWords: settings.showsLiveWords)
            }
        #endif
        return keyboard.publish(setup: setup, options: options)
    }

    /// The chosen model, if the keyboard can read it. Not whether the app has looked at it yet: the keyboard goes on with
    /// it meanwhile, and iOS may end the app before it has.
    private var keyboardModel: ModelCatalog.Model? {
        guard let keyboardModels, let id = settings.activeModelID, let model = library.catalog.model(id: id),
            keyboardModels.has(model)
        else { return nil }
        return model
    }

    private var hasModelForDictation: Bool {
        keyboardModels == nil ? library.hasUsableModel : keyboardModel != nil
    }
}

#if DEBUG
    /// Replaces the microphone, for the Simulator and for screenshots.
    ///
    /// `--demo` uses made-up audio, a made-up transcript and made-up learned words, and needs no model. The keyboard then
    /// learns nothing. `DemoDictation.Event` names what else can be asked for, and `--onboarding` starts the app like the
    /// first time, with a made-up download and the real question for the microphone.
    ///
    /// `--audio <file>` plays a recording to the real engine.
    private struct Demo {
        let source: any AudioSource
        /// Nil means the real engine.
        let engine: FakeSpeechEngine?

        init?(arguments: [String]) throws {
            if let demo = DemoDictation(arguments: arguments) {
                source = demo.makeSource()
                engine = FakeSpeechEngine(
                    responses: Array(repeating: .text(DemoDictation.text), count: 100),
                    draft: { try demo.draft(of: $0, after: $1) }, delay: DemoDictation.delay, isPrepared: true
                )
            } else if let index = arguments.firstIndex(of: "--audio"), index + 1 < arguments.count {
                let audio = try FixtureAudioSource.samples(contentsOf: URL(filePath: arguments[index + 1]))
                source = FixtureAudioSource(audio, isRealTime: true)
                engine = nil
            } else {
                return nil
            }
        }
    }
#endif
