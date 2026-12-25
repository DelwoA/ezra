import EzraAudio
import EzraFormatting
import EzraIPC
import Foundation

/// The speech model of the keyboard, as `DictationHost` uses it.
public protocol KeyboardEngine: Sendable {
    /// Whether the app has put this model where the keyboard can read it.
    func has(_ model: String) -> Bool
    /// False if loading it seems to end the keyboard. Only a tap of the user may then try it again.
    func mayLoadByItself(_ model: String) -> Bool
    /// A model is in memory, so that it can answer now.
    var isReady: Bool { get }
    /// Returns once this one is. For the first time after an installation, that takes about a minute.
    func load(_ model: String) async throws
    /// Call `load` first. One text at a time.
    func transcribe(_ audio: PCM16kMono, isDraft: Bool) async throws -> Transcript
}

/// The reasons why there is no model that the user can do something about.
public enum KeyboardEngineError: Error, Equatable {
    case noModel
    case noMemory
}

/// The host in the keyboard: records and writes dictations where they are asked for, without the app.
///
/// It keeps to the same contract as the app does, in a folder of the keyboard's own, so that `DictationClient` follows it as
/// it follows the app. Every step is in a file before the next one starts, because iOS can end a keyboard at any moment.
/// The next keyboard, in whatever app, finds the recording and writes its text without being asked.
///
/// Call everything on the main actor. `HostSession` says what is true, and this only carries it out.
@MainActor
public final class DictationHost {
    public struct Tools {
        public var source: any AudioSource
        public var engine: any KeyboardEngine
        public var glossary: () -> Glossary
        /// Asks iOS for time after the keyboard has left the screen, and returns what gives it back.
        public var holdOn: () -> (() -> Void)
        /// As in `HostSession`.
        public var learn: (String) -> Void
        /// Tells the client to read the files again. Never call the client from here at once: it may be in the middle of
        /// the step that has led to this.
        public var hasNews: () -> Void

        public init(
            source: any AudioSource, engine: any KeyboardEngine, glossary: @escaping () -> Glossary,
            holdOn: @escaping () -> (() -> Void), learn: @escaping (String) -> Void,
            hasNews: @escaping () -> Void
        ) {
            self.source = source
            self.engine = engine
            self.glossary = glossary
            self.holdOn = holdOn
            self.learn = learn
            self.hasNews = hasNews
        }
    }

    /// One request, from its start until nothing works for it any more.
    @MainActor
    private final class Run {
        let id: UUID
        /// The one that has started it. After another keyboard has taken over, it may not write any more.
        let session: HostSession
        var isStopRequested = false
        /// The keyboard has left the screen in the middle, so the user did not end it.
        var wasLeft = false
        /// The model was in memory for it.
        var hadModel = false
        var task: Task<Void, Never>?

        init(id: UUID, session: HostSession) {
            self.id = id
            self.session = session
        }
    }

    private let store: HostStore
    /// Where the app says what the user has chosen. Nil without the App Group.
    private let app: KeyboardStore?
    private let sounds: SoundFolder
    private let tools: Tools
    private let recorder: DictationRecorder
    /// iOS takes the keyboard away for a moment when an app replaces its field. That is not the end of a dictation.
    private let patience: Duration
    /// Another keyboard that still records writes ten times a second, and stops within a moment after this one has come. A
    /// recording that has not grown for so long is complete.
    private let stillness: Duration

    private var session: HostSession?
    private var run: Run?
    /// As in the app: after X, the model can still be busy with a dictation that is over.
    private var modelIsFree: Task<Void, Never>?
    private var draftHealth = DraftHealth()
    private var draftHealthModel: String?
    private var isOnScreen = false
    private var leaving: Task<Void, Never>?
    private var cleaning: Task<Void, Never>?
    private var giveTimeBack: (() -> Void)?

    /// - Parameters:
    ///   - directory: the keyboard's own folder. Its recordings are in there too.
    ///   - app: the folder that the app writes to.
    public init(
        directory: URL, app: URL?, patience: Duration = .seconds(2), stillness: Duration = .seconds(1),
        tools: Tools
    ) {
        store = HostStore(directory: directory)
        self.app = app.map(KeyboardStore.init)
        sounds = SoundFolder(directory.appending(path: "sounds", directoryHint: .isDirectory))
        self.patience = patience
        self.stillness = stillness
        self.tools = tools
        recorder = DictationRecorder(
            source: tools.source, maximumDuration: .seconds(DictationLimit.duration))
    }

    /// Something records or writes, so the model has to stay.
    public var isBusy: Bool { run != nil }

    /// The model that the app has chosen, if the keyboard can use it.
    public var model: String? {
        guard let model = session?.status.dictation?.model, tools.engine.has(model) else { return nil }
        return model
    }

    // MARK: The keyboard comes and goes

    /// Call it before the client's `appear`, which asks right away whether anybody is there.
    public func appear() {
        isOnScreen = true
        leaving?.cancel()
        leaving = nil
        returnTime()
        takeOver()
        session?.cleanUp(now: .now)
        follow()
        writeSavedSound()
    }

    /// Text that is being written goes on for as long as iOS allows. A recording ends soon, because nobody sees any more
    /// that the microphone is on.
    public func leave() {
        isOnScreen = false
        guard let run, giveTimeBack == nil else { return }
        // If iOS ends it out here, that says nothing about the recording. And the user may be in another app already, whose
        // keyboard would wait for a tap.
        removeMark(of: run)
        giveTimeBack = tools.holdOn()
        leaving = Task { [weak self, patience] in
            try? await Task.sleep(for: patience)
            guard !Task.isCancelled else { return }
            self?.endRecording(of: run)
        }
    }

    private func endRecording(of run: Run) {
        guard self.run === run, !run.isStopRequested else { return }
        run.wasLeft = true
        stop(run)
    }

    private func returnTime() {
        giveTimeBack?()
        giveTimeBack = nil
    }

    /// Makes this keyboard the one that writes. iOS can keep one for each app, and what another one has left undone is
    /// found here.
    private func takeOver() {
        guard session?.isInCharge != true else { return }
        run?.task?.cancel()
        session = HostSession(store: store, sounds: SavedSoundFiles(sounds), now: .now, learn: tools.learn) {
            [hasNews = tools.hasNews] kind in
            if kind == .statusChanged { hasNews() }
        }
    }

    /// Call it when the app says that something has changed.
    public func follow() {
        // Another keyboard has the files now. It hears the same.
        guard let session, session.isInCharge else { return }
        let hadModel = model != nil
        var status: StatusRecord?
        var choices: DictationOptions?
        do {
            status = try app?.readStatus()
            choices = status?.dictation
        } catch {
            // Closed files say nothing new, so the last choices stay.
            choices = session.status.dictation
        }
        let setup: StatusRecord.Setup =
            if let status, status.setup != .ready {
                status.setup
            } else if let model = choices?.model, tools.engine.has(model) {
                .ready
            } else {
                .needsModel
            }
        session.follow(status, setup: setup, now: .now)
        // A recording may have waited for it.
        if !hadModel, isOnScreen { writeSavedSound() }
    }

    // MARK: What the client asks for

    /// The client's `post`.
    public func receive(_ kind: DarwinNotification.Kind) {
        takeOver()
        switch kind {
        case .probe: session?.answerProbe(now: .now)
        case .intentChanged: readIntent()
        default: break
        }
    }

    private func readIntent() {
        guard let session else { return }
        // Asked once, so that the client and the dictation hear the same.
        let offersWords = offersWords
        switch session.handleIntent(canRecord: true, offersWords: offersWords, now: .now) {
        case .start(let id): begin(id) { await self.record(for: $0, withWords: offersWords) }
        case .finish(let id): if let run, run.id == id { stop(run) }
        case .cancel(let id): if run?.id == id { run?.task?.cancel() }
        case .recover(let id): begin(id) { await self.writeText(for: $0) }
        case nil: break
        }
    }

    /// What an earlier keyboard has recorded and could not write any more.
    private func writeSavedSound() {
        guard run == nil, let session, session.isInCharge, let model, tools.engine.mayLoadByItself(model),
            case .recover(let id) = session.recoverSavedSound(isAsked: false, now: .now)
        else { return }
        begin(id) { await self.writeText(for: $0) }
    }

    /// The latest request wins, so a running dictation is discarded.
    private func begin(_ id: UUID, _ work: @escaping (Run) async -> Void) {
        guard let session else { return }
        let previous = run?.task
        previous?.cancel()
        let next = Run(id: id, session: session)
        run = next
        next.task = Task {
            await previous?.value
            await work(next)
            guard run === next else { return }
            run = nil
            // It was cancelled because another keyboard had taken over, and this one was in front again.
            if next.session !== self.session { writeSavedSound() }
            if run == nil { returnTime() }
        }
    }

    private func stop(_ run: Run) {
        run.isStopRequested = true
        recorder.stop()
    }

    /// Nothing is said for a request whose place another keyboard has taken: that one has its recording, and writes the
    /// files now.
    private func tell(_ run: Run, _ report: (HostSession) -> Void) {
        guard run.session.isInCharge else {
            run.task?.cancel()
            return
        }
        report(run.session)
    }

    // MARK: A dictation

    private func record(for run: Run, withWords: Bool) async {
        guard !Task.isCancelled else { return tell(run) { $0.cleanUp(now: .now) } }
        // It had to wait for the one before, and the user has not. A microphone that comes on now would listen to nobody.
        guard !run.isStopRequested else { return fail(run, with: DictationError.noSpeech) }
        guard let model else { return fail(run, with: KeyboardEngineError.noModel) }
        let processor = makeProcessor(model, drafts: withWords ? drafts(for: run) : nil)
        defer { processor.cancel() }
        // At the tap, so that it is there long before the first words. What goes wrong comes up with the first text.
        Task { [engine = tools.engine] in try? await engine.load(model) }
        var recording: Recording?
        do {
            let sound = sounds.writer(for: run.id)
            let recorded = try await listen(for: run, into: processor, sound: sound)
            recording = recorded
            tell(run) { session in
                // The last pieces may not have come that far.
                session.publish(savesSound: sound.extent.savesSound, for: run.id, now: .now)
                session.startedTranscribing(
                    run.id, wasCutOff: recorded.end == .cutOff || run.wasLeft, now: .now)
            }
            finish(run, with: try await processor.finish(formatter: formatter).text)
        } catch is CancellationError where Task.isCancelled {
            // Whoever cancelled it has said so. Only now nothing writes its recording any more.
            tell(run) { $0.cleanUp(now: .now) }
        } catch {
            // If nothing was said before the cut, the cut is what the user has to know.
            let isSilentCut =
                (recording?.end == .cutOff || run.wasLeft) && error as? DictationError == .noSpeech
            fail(run, with: isSilentCut ? AudioError.interrupted : error)
        }
    }

    /// As in the app, everything that touches the disk runs on the task that records.
    private func listen(
        for run: Run, into processor: DictationProcessor, sound: SoundWriter
    ) async throws -> Recording {
        // A stream instead of a task for each update, so that updates stay in order.
        let (updates, continuation) = AsyncStream.makeStream(of: SoundWriter.Extent.self)
        let reports = Task {
            var lastSaved: SoundWriter.Extent?
            for await saved in updates {
                // The recording is over, and the microphone may already belong to the next one.
                guard !Task.isCancelled else { return }
                // Another keyboard has taken over. It has the recording, and waits until nothing more is added to it. Not
                // cancelled, because that would drop the sound on its way to the file.
                guard run.session.isInCharge else { return stop(run) }
                // The user stopped while the microphone was still starting, when there was nothing to stop.
                if run.isStopRequested { recorder.stop() }
                guard saved != lastSaved else { continue }
                tell(run) { session in
                    if lastSaved == nil {
                        session.startedRecording(run.id, savesSound: saved.savesSound, now: .now)
                    } else {
                        session.publish(savesSound: saved.savesSound, for: run.id, now: .now)
                    }
                }
                lastSaved = saved
            }
        }
        defer {
            sound.close()
            continuation.finish()
            reports.cancel()
        }
        return try await recorder.record { [store] in
            // First, so that nobody sees or hears of a sound that is not safe.
            sound.append($0.samples)
            if let level = $0.level { try? store.writeMeter(level) }
            processor.append($0.samples)
            continuation.yield(sound.extent)
        }
    }

    // MARK: A saved recording

    private func writeText(for run: Run) async {
        guard !Task.isCancelled else { return tell(run) { $0.cleanUp(now: .now) } }
        guard let model else { return fail(run, with: KeyboardEngineError.noModel) }
        let processor = makeProcessor(model, drafts: nil)
        defer {
            processor.cancel()
            // After every outcome. Only a keyboard that ends in the middle leaves it there.
            removeMark(of: run)
        }
        do {
            // Before the mark: a model that ends the keyboard is not the recording's fault.
            try await Task { [engine = tools.engine] in try await engine.load(model) }.valueUnlessCancelled()
            try Task.checkCancellation()
            // iOS may have paused this keyboard until now, and another one writes the text.
            guard run.session.isInCharge else { return }
            if isOnScreen { try sounds.markAsTried(run.id) }
            try await Self.read(run.id, in: sounds, until: stillness, into: processor)
            finish(run, with: try await processor.finish(formatter: formatter).text)
        } catch is CancellationError where Task.isCancelled {
            tell(run) { $0.cleanUp(now: .now) }
        } catch {
            fail(run, with: error)
        }
    }

    /// The mark of another keyboard stays.
    private func removeMark(of run: Run) {
        if run.session.isInCharge { try? sounds.removeMark(of: run.id) }
    }

    /// Five minutes are 19 MB in memory, which is too much for a keyboard. So the next second is read when the model has
    /// nearly caught up. Not on the main actor.
    nonisolated private static func read(
        _ id: UUID, in sounds: SoundFolder, until stillness: Duration, into processor: DictationProcessor
    ) async throws {
        var position = 0
        while true {
            try Task.checkCancellation()
            let samples = try sounds.samples(of: id, from: position, count: PCM16kMono.sampleRate)
            guard !samples.isEmpty else {
                guard try sounds.hasGrown(id, within: stillness) else { return }
                try await Task.sleep(for: stillness / 10)
                continue
            }
            processor.append(samples)
            position += samples.count
            await processor.waitForRoom()
        }
    }

    // MARK: The text

    private func makeProcessor(_ model: String, drafts: Drafts?) -> DictationProcessor {
        let processor = DictationProcessor(previous: modelIsFree, drafts: drafts) {
            [engine = tools.engine] audio in
            // Again, because it goes when it was not needed for a while.
            try await engine.load(model)
            // That can take a minute, and the user has not waited.
            try Task.checkCancellation()
            return try await engine.transcribe(audio, isDraft: false)
        }
        modelIsFree = processor.modelIsFree
        return processor
    }

    private var formatter: TranscriptFormatter {
        TranscriptFormatter(
            removesFillers: session?.status.dictation?.removesFillers ?? true, glossary: tools.glossary())
    }

    private func finish(_ run: Run, with text: String) {
        tell(run) { session in
            guard let end = session.complete(run.id, text: text, now: .now) else { return }
            // The client may never fetch it. If this keyboard is gone by then, the next one deletes it.
            cleaning?.cancel()
            cleaning = Task { [weak self] in
                try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow))
                guard !Task.isCancelled, let session = self?.session, session.isInCharge else { return }
                session.cleanUp(now: .now)
            }
        }
    }

    private func fail(_ run: Run, with error: any Error) {
        tell(run) { $0.fail(run.id, error: Self.failure(for: error), now: .now) }
    }

    static func failure(for error: any Error) -> StatusRecord.Failure {
        switch error {
        case DictationError.noSpeech: .noSpeech
        case AudioError.interrupted: .interrupted
        case AudioError.microphoneDenied: .microphoneDenied
        case AudioError.microphoneInUse: .microphoneInUse
        case AudioError.microphoneBlocked: .microphoneBlocked
        case is AudioError: .microphoneSilent
        case KeyboardEngineError.noModel: .modelMissing
        case KeyboardEngineError.noMemory: .outOfMemory
        default: .engineFailed
        }
    }

    // MARK: Live words

    private var offersWords: Bool {
        guard let options = session?.status.dictation, options.showsWords else { return false }
        // Starts again with each model.
        if draftHealthModel != options.model {
            draftHealthModel = options.model
            draftHealth = DraftHealth()
        }
        return draftHealth.end == nil && mayDraft
    }

    private var mayDraft: Bool {
        let process = ProcessInfo.processInfo
        return Drafts.mayRun(at: process.thermalState, isLowPowerMode: process.isLowPowerModeEnabled)
    }

    /// The words get the same formatting as the final text, so that few of them change at the tick.
    private func drafts(for run: Run) -> Drafts {
        let formatter = formatter
        return Drafts(health: draftHealth) { [weak self] in
            await self?.draftPermission(for: run) ?? .never
        } transcribe: { [engine = tools.engine] audio in
            try await engine.transcribe(audio, isDraft: true)
        } show: { [weak self] text in
            // Off the main thread.
            let words = text.map { formatter.format($0) }
            await self?.show(words, for: run)
        }
    }

    /// Not with `tell`, which cancels: another keyboard may have taken over, and the last sound is still on its way to the
    /// file.
    private func show(_ words: String?, for run: Run) {
        guard run.session.isInCharge else { return }
        run.session.publish(words: words, for: run.id, now: .now)
    }

    /// Unlike the final text, a draft waits for nothing: not for the model, and not for somebody to look.
    private func draftPermission(for run: Run) -> Drafts.Permission {
        guard !run.isStopRequested else { return .later }
        guard mayDraft else { return .never }
        guard tools.engine.isReady else {
            // It goes when nobody has spoken for a while, and the next chunk may be half a minute away. Once, because a
            // model that cannot be loaded says so with the text.
            if run.hadModel, let model {
                run.hadModel = false
                Task { [engine = tools.engine] in try? await engine.load(model) }
            }
            return .later
        }
        run.hadModel = true
        return isOnScreen ? .now(isInFront: true) : .later
    }
}
