import EzraAudio
import EzraDictation
import EzraFormatting
import EzraIPC
import UIKit

/// Dictation without the app: the microphone, the model and the host, put together for the keyboard.
final class OwnDictation {
    let client: DictationClient
    private var host: DictationHost?
    private let microphone: WebMicrophone
    private let model: SpeechModel
    /// iOS can make a second keyboard in the same process while the first one still writes.
    private static var sharedModel: SpeechModel?
    /// The last one that came on the screen.
    private static weak var front: OwnDictation?
    #if DEBUG
        /// See `DemoDictation`.
        private let demo: DemoTools
    #endif
    /// Where the app writes what the user has chosen.
    private let app: KeyboardStore
    private var isOnScreen = false
    private var loading: Task<Void, Never>?

    /// The page of the microphone waits for so long, so that it never slows down how the keyboard comes up.
    private static let calm = Duration.milliseconds(600)

    /// Nil if this build cannot reach the App Group.
    ///
    /// - Parameters:
    ///   - parent: the view that holds the page of the microphone.
    ///   - learn: gets the text of each dictation that has arrived in a field that is not private, once its file is deleted.
    ///   - hasNews: called when the client has to look at the files again, and never in the middle of what it does.
    init?(
        identity: AppIdentity, in parent: @escaping () -> UIView?, learn: @escaping (String) -> Void,
        hasNews: @escaping () -> Void
    ) {
        let groupID = identity.appGroupID
        guard let directory = IPCLocation.directory(appGroupID: groupID),
            let models = ModelLocation.directory(appGroupID: groupID)
        else { return nil }
        let own = URL.applicationSupportDirectory.appending(path: "dictation", directoryHint: .isDirectory)
        let glossary = GlossaryStore(
            url: directory.deletingLastPathComponent().appending(path: "glossary.json"))
        let microphone = WebMicrophone(in: parent)
        let model = Self.sharedModel ?? SpeechModel(folder: models)
        Self.sharedModel = model
        let post = Post()
        client = DictationClient(
            store: KeyboardStore(directory: own), privateDirectory: own, urlScheme: identity.urlScheme,
            isHostHere: true, post: { post.host?.receive($0) })
        app = KeyboardStore(directory: directory)
        self.microphone = microphone
        self.model = model
        #if DEBUG
            demo = DemoTools(source: microphone.source, engine: model)
            let (source, engine): (any AudioSource, any KeyboardEngine) = (demo, demo)
        #else
            let (source, engine): (any AudioSource, any KeyboardEngine) = (microphone.source, model)
        #endif
        host = DictationHost(
            directory: own, app: directory,
            tools: .init(
                source: source, engine: engine,
                // Without one, or with one that a newer app has written, the text stays as it is.
                glossary: { (try? Glossary(entries: glossary.load())) ?? .empty },
                holdOn: { [weak self] in
                    let end = ExtraTime.take()
                    // Until then, iOS may let go of the keyboard's view, but not of the microphone, which has to be stopped.
                    let keyboard = self
                    return {
                        keyboard?.rest()
                        end()
                    }
                },
                learn: learn, hasNews: { Task { hasNews() } }))
        post.host = host
    }

    /// The client needs somebody to ask before there is a host.
    private final class Post { weak var host: DictationHost? }

    /// Call before the client's `appear`.
    func appear() {
        isOnScreen = true
        Self.front = self
        // The app shows whether the keyboard works.
        try? app.writeSeen(at: .now)
        host?.appear()
        followDemo()
        loading?.cancel()
        loading = Task { [weak self] in
            try? await Task.sleep(for: Self.calm)
            guard !Task.isCancelled else { return }
            self?.microphone.load()
            self?.prepare()
        }
    }

    /// What is under way goes on for as long as iOS allows.
    func leave() {
        isOnScreen = false
        loading?.cancel()
        model.leave()
        host?.leave()
        if host?.isBusy != true { rest() }
    }

    /// Call before the last reference goes while the keyboard stays: its view would keep the page.
    func close() { microphone.unload() }

    /// The app has changed something.
    func follow() {
        host?.follow()
        followDemo()
        prepare()
    }

    /// The keyboard needs its memory for something else, as for the emoji. Not in the middle of a dictation.
    func makeRoom() {
        guard host?.isBusy != true else { return }
        microphone.unload()
        // Another keyboard in this process may be writing with it.
        if let front = Self.front, front !== self, front.isOnScreen { return }
        Task { [model] in await model.letGo() }
    }

    /// iOS prepares the model for the first time, so the text takes up to a minute.
    var isGettingReady: Bool {
        guard let name = host?.model else { return false }
        return !model.isReady && !model.isPrepared(name)
    }

    private func followDemo() {
        #if DEBUG
            demo.use(host?.model)
        #endif
    }

    private func prepare() {
        guard isOnScreen, let name = host?.model, !model.isPrepared(name) else { return }
        Task { [model] in await model.prepareByItself(name) }
    }

    /// A keyboard that is not on the screen lives longer with less.
    private func rest() { if !isOnScreen { makeRoom() } }
}
