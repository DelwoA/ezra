import EzraAudio
import EzraDictation
import EzraFormatting
import EzraIPC
import EzraInference
import Foundation
import Observation

/// One dictation: record, transcribe, report. Only the keyboard starts one. Also writes the text of a recording that an
/// earlier run has left behind.
@Observable
final class DictationController {
    /// What the keyboard needs to know about its request.
    enum Report {
        /// `saved` is how much of the recording is in its file.
        case recording(saved: SoundWriter.Extent)
        /// How much of it is there now. On a full iPhone, the rest is only in memory.
        case saved(SoundWriter.Extent)
        /// What was said so far, or nil if there will be no more words in this dictation. It can come after the end.
        case words(String?)
        /// `wasCutOff`: the recording ended before the user stopped it.
        case transcribing(wasCutOff: Bool)
        case finished(text: String)
        case failed(StatusRecord.Failure)
        case cancelled
    }

    enum Phase: Equatable {
        case idle
        case recording
        case transcribing
        case finished(Recording.End)
        case failed(message: String)
        /// There is no speech model, or iOS still prepares it.
        case modelMissing
        /// The user refused the microphone. Only the Settings app can change that.
        case microphoneDenied
    }

    private struct Recovery {
        var done = Duration.zero
        var total = Duration.zero
    }

    /// One piece of a recording, after it was saved.
    nonisolated private struct Heard: Sendable {
        let update: RecordingUpdate
        let saved: SoundWriter.Extent
    }

    private(set) var phase = Phase.idle
    /// The latest one, also after it ended.
    private(set) var requestId: UUID?
    private(set) var elapsed = Duration.zero
    /// How much of a saved recording is a text already. Nil for a dictation that was recorded just now.
    private var recovery: Recovery?

    @ObservationIgnored private let recorder: DictationRecorder
    @ObservationIgnored private let engine: any SpeechEngine
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let library: ModelLibrary
    @ObservationIgnored private let glossary: GlossaryLibrary
    @ObservationIgnored private let session: SessionController
    @ObservationIgnored private let liveWordsTest: LiveWordsTest
    @ObservationIgnored private let sounds: SoundFolder
    @ObservationIgnored var onReport: ((UUID, Report) -> Void)?
    /// Called with the loudness of each piece of sound, on the task that records.
    @ObservationIgnored var writeLevel: @Sendable (Float) -> Void = { _ in }
    private var work: Task<Void, Never>?
    /// After X, the model can still be busy with a dictation that is over. The next one records at once, and waits for
    /// this before it uses the model.
    @ObservationIgnored private var modelIsFree: Task<Void, Never>?
    /// What the drafts of earlier dictations showed about this iPhone and the model `draftHealthModelID`.
    @ObservationIgnored private var draftHealth = DraftHealth()
    @ObservationIgnored private var draftHealthModelID: String?
    @ObservationIgnored private var isStopRequested = false
    @ObservationIgnored private var isActive = true
    @ObservationIgnored private var leftDuringTranscription = false
    @ObservationIgnored private var backgroundTime: BackgroundTime?
    @ObservationIgnored private var waiting: [CheckedContinuation<Void, Never>] = []

    /// True when the app has what it needs apart from the model, as with a made-up engine.
    let needsModel: Bool
    let needsMicrophone: Bool

    init(
        session: SessionController, engine: any SpeechEngine, settings: AppSettings, library: ModelLibrary,
        glossary: GlossaryLibrary, liveWordsTest: LiveWordsTest, sounds: SoundFolder,
        needsMicrophone: Bool = true
    ) {
        recorder = DictationRecorder(
            source: session.source, maximumDuration: .seconds(DictationLimit.duration))
        self.session = session
        self.engine = engine
        self.settings = settings
        self.library = library
        self.glossary = glossary
        self.liveWordsTest = liveWordsTest
        self.sounds = sounds
        self.needsMicrophone = needsMicrophone
        needsModel = !(engine is FakeSpeechEngine)
    }

    /// From the request until its text is ready, or it failed or was cancelled.
    var isRunning: Bool { work != nil }

    /// The latest dictation is a saved recording and not a new one.
    var isRecovery: Bool { recovery != nil }

    /// How much of it is a text already, from 0 to 1.
    var recovered: Double {
        guard let recovery, recovery.total > .zero else { return 0 }
        return min(recovery.done / recovery.total, 1)
    }

    /// The latest request wins, so a running dictation is discarded.
    ///
    /// - Parameter withWords: whether the keyboard was told to expect words.
    func start(_ newRequestId: UUID, withWords: Bool) {
        begin(newRequestId) { await self.run(for: newRequestId, withWords: withWords) }
    }

    /// Whether the text of a saved recording can be written, now or once the model is loaded. Not while iOS prepares it
    /// for minutes: nothing should wait for that, and whoever wants the text asks again when `hasUsableModel` changes.
    var canRecover: Bool { !needsModel || library.hasUsableModel }

    /// Writes the text of a saved recording. Needs no microphone. A run of the same request that is still busy, as after
    /// iOS has paused the app, ends first.
    func recover(_ requestId: UUID) {
        begin(requestId) { await self.writeText(of: requestId) }
        // At once, so that nobody sees a microphone that starts.
        recovery = Recovery()
        phase = .transcribing
    }

    /// As after every request that opened the app: the work goes on after the swipe back, and the rest can be said as a new
    /// dictation at once.
    func startSessionForRecovery() {
        guard isRecovery, isRunning, canRecover, isActive, settings.sessionTimeout != .off,
            !needsMicrophone || MicrophoneSource.permission == .granted
        else { return }
        session.start()
    }

    private func begin(_ newRequestId: UUID, _ run: @escaping () async -> Void) {
        work?.cancel()
        // Set now and not when the work starts, so that a stop or cancel that follows at once is not lost.
        requestId = newRequestId
        isStopRequested = false
        // Nobody should see how the previous one ended.
        phase = .idle
        elapsed = .zero
        recovery = nil
        let previous = work
        let next = Task {
            await previous?.value
            await run()
        }
        work = next
        Task {
            await next.value
            if work == next { work = nil }
        }
    }

    /// Stops recording and transcribes what was said.
    func stop() {
        isStopRequested = true
        recorder.stop()
    }

    /// Discards the dictation.
    func cancel() {
        work?.cancel()
    }

    /// A session keeps the microphone on while the app is not on screen, so recording goes on.
    func setActive(_ active: Bool) {
        isActive = active
        if !active { leftDuringTranscription = true }
        wake()
    }

    /// Uses its own request and not the property: a newer one may have replaced it, and must not get this one's
    /// reports.
    private func run(for requestId: UUID, withWords: Bool) async {
        let report = { [onReport] (report: Report) -> Void in
            onReport?(requestId, report)
        }
        guard !Task.isCancelled else { return report(.cancelled) }
        // First, because without a model there is no reason to ask for the microphone. A model that is still
        // loading is fine: the user can speak while it gets ready.
        guard !needsModel || library.hasUsableModel else {
            phase = .modelMissing
            return report(.failed(.modelMissing))
        }
        if needsMicrophone, !(await MicrophoneSource.requestPermission()) {
            phase = .microphoneDenied
            return report(.failed(.microphoneDenied))
        }
        // iOS starts the microphone only while the app is on screen. A request that comes too late must fail
        // now, and not start recording whenever the user opens the app again.
        guard isActive || session.isActive else {
            phase = .failed(message: UserMessage.text(for: AudioError.microphoneUnavailable))
            return report(.failed(.interrupted))
        }
        elapsed = .zero
        phase = .recording
        let heat = ProcessInfo.processInfo.thermalState
        let processor = DictationProcessor(
            previous: modelIsFree,
            drafts: withWords ? drafts(for: requestId) : nil
        ) { [weak self] audio in
            guard let self else { throw CancellationError() }
            return try await transcribe(audio)
        }
        modelIsFree = processor.modelIsFree
        let cost = liveWordsTest.measureCost()
        var recording: Recording?
        // Not only at the end: when a call takes the microphone, iOS pauses the app within seconds.
        takeBackgroundTime("recording")
        defer {
            processor.cancel()
            cost.finish()
            endBackgroundTime()
            session.endUse()
        }
        do {
            try session.beginUse()
            let sound = sounds.writer(for: requestId)
            let recorded = try await record(into: processor, sound: sound, cost: cost, report: report)
            recording = recorded
            // The last pieces may not have come that far.
            report(.saved(sound.extent))
            cost.recordingEnded()
            // The full time for the text. People tap Stop and swipe back at once, and after a call there is no microphone
            // that keeps the app going.
            takeBackgroundTime("transcription")
            phase = .transcribing
            wake()
            report(.transcribing(wasCutOff: recorded.end == .cutOff))
            let dictation = try await processor.finish(formatter: formatter)
            phase = .finished(recorded.end)
            report(.finished(text: dictation.text))
            addToLiveWordsTest(
                processor, cost: cost, recorded: recorded.duration, textAfterTick: dictation.latency,
                heatBefore: heat)
        } catch is CancellationError where Task.isCancelled {
            phase = .idle
            report(.cancelled)
        } catch {
            // Only for a recording that failed. After one that was cut off, the user can have started a new session.
            if recording == nil, error is AudioError { session.end(.interrupted) }
            // If nothing was said before the cut, the cut is what the user has to know.
            let isSilentCut = recording?.end == .cutOff && error as? DictationError == .noSpeech
            let reason: any Error = isSilentCut ? AudioError.interrupted : error
            phase = .failed(message: UserMessage.text(for: reason))
            report(.failed(UserMessage.failure(for: reason)))
            if let recording {
                addToLiveWordsTest(
                    processor, cost: cost, recorded: recording.duration, textAfterTick: nil, heatBefore: heat)
            }
        }
    }

    /// Everything here that touches the disk runs on the task that records: not in the tap of the microphone, and not on
    /// the main actor.
    private func record(
        into processor: DictationProcessor, sound: SoundWriter, cost: DictationCostRecorder,
        report: @escaping (Report) -> Void
    ) async throws -> Recording {
        // A stream instead of a task for each update, so that updates stay in order.
        let (updates, continuation) = AsyncStream.makeStream(of: Heard.self)
        let display = Task {
            var lastSaved: SoundWriter.Extent?
            for await heard in updates {
                // The user stopped while the microphone was still starting, when there was nothing to stop.
                if isStopRequested { recorder.stop() }
                if lastSaved == nil {
                    report(.recording(saved: heard.saved))
                } else if heard.saved != lastSaved {
                    report(.saved(heard.saved))
                }
                lastSaved = heard.saved
                elapsed = heard.update.duration
            }
        }
        defer {
            sound.close()
            continuation.finish()
            display.cancel()
        }
        let writeLevel = writeLevel
        return try await recorder.record {
            // First, so that nobody sees or hears of a sound that is not safe. A full iPhone changes nothing for the
            // text of a dictation that comes to its end.
            sound.append($0.samples)
            // The keyboard's sign that the dictation goes on. The main actor may be too busy to give one in time.
            if let level = $0.level { writeLevel(level) }
            processor.append($0.samples)
            cost.heard(recorded: $0.duration)
            continuation.yield(Heard(update: $0, saved: sound.extent))
        }
    }

    // MARK: Saved recordings

    private func writeText(of requestId: UUID) async {
        let report = { [onReport] (report: Report) -> Void in
            onReport?(requestId, report)
        }
        guard !Task.isCancelled else { return report(.cancelled) }
        guard canRecover else {
            phase = .modelMissing
            return report(.failed(.modelMissing))
        }
        phase = .transcribing
        // People go back at once, and there may be no session.
        takeBackgroundTime("transcription")
        let processor = DictationProcessor(previous: modelIsFree) { [weak self] audio in
            guard let self else { throw CancellationError() }
            let transcript = try await transcribe(audio)
            // The model can come back to a run that is over, while the next one is counting.
            try Task.checkCancellation()
            await advance(by: audio.duration)
            return transcript
        }
        modelIsFree = processor.modelIsFree
        defer {
            processor.cancel()
            // After every outcome. Only an app that ends in the middle leaves it there.
            try? sounds.removeMark(of: requestId)
            endBackgroundTime()
        }
        do {
            // Before the mark: a model that ends the app is not the recording's fault.
            if needsModel { try await library.waitUntilReady() }
            try Task.checkCancellation()
            try sounds.markAsTried(requestId)
            let sound = try await Task.detached { [sounds] in try sounds.samples(of: requestId) }.value
            try Task.checkCancellation()
            recovery = Recovery(total: sound.duration)
            await Task.detached { processor.append(sound.samples) }.value
            let dictation = try await processor.finish(formatter: formatter)
            phase = .finished(.stopped)
            report(.finished(text: dictation.text))
        } catch is CancellationError where Task.isCancelled {
            phase = .idle
            report(.cancelled)
        } catch SpeechEngineError.notPrepared {
            phase = .modelMissing
            report(.failed(.modelMissing))
        } catch  where ModelStorage.isOutOfSpace(error) {
            phase = .failed(message: UserMessage.noRoomForText)
            report(.failed(UserMessage.failure(for: error)))
        } catch {
            phase = .failed(message: UserMessage.text(for: error))
            report(.failed(UserMessage.failure(for: error)))
        }
    }

    private func advance(by duration: Duration) {
        recovery?.done += duration
        // The session would end after its usual time, although the app still works.
        session.extend()
    }

    /// Transcribes one chunk, often while the user is in another app. iOS may refuse the Neural Engine there.
    /// The chunk is then tried again once the user comes back.
    private func transcribe(_ audio: PCM16kMono) async throws -> Transcript {
        if needsModel { try await library.waitUntilReady() }
        while true {
            leftDuringTranscription = !isActive
            do {
                return try await engine.transcribe(audio, options: .init())
            } catch  where leftDuringTranscription && !Task.isCancelled {
                // Let the user finish speaking first.
                await wait { self.isActive || self.phase != .recording }
                if !isActive {
                    // Nothing more can happen until the user opens the app, so the microphone must not stay on.
                    // iOS then pauses the app, and the keyboard asks the user to open it.
                    session.end(.needsForeground)
                    endBackgroundTime()
                    await wait { self.isActive }
                }
                try Task.checkCancellation()
            }
        }
    }

    private var formatter: TranscriptFormatter {
        TranscriptFormatter(removesFillers: settings.removesFillers, glossary: glossary.glossary)
    }

    // MARK: Live words

    /// Whether a dictation that starts now can show words.
    var offersWords: Bool {
        settings.showsLiveWords && currentDraftHealth().end == nil && mayDraft
    }

    /// The words get the same formatting as the final text, so that few of them change at the tick.
    private func drafts(for requestId: UUID) -> Drafts {
        let formatter = self.formatter
        return Drafts(health: currentDraftHealth()) { [weak self] in
            await self?.draftPermission ?? .never
        } transcribe: { [engine] audio in
            try await engine.transcribe(audio, options: .init(isDraft: true))
        } show: { [weak self] text in
            // Off the main thread.
            let words = text.map { formatter.format($0) }
            await self?.report(words: words, for: requestId)
        }
    }

    private func report(words: String?, for requestId: UUID) {
        onReport?(requestId, .words(words))
    }

    /// Starts again with each model.
    private func currentDraftHealth() -> DraftHealth {
        if draftHealthModelID != settings.activeModelID {
            draftHealthModelID = settings.activeModelID
            draftHealth = DraftHealth()
        }
        return draftHealth
    }

    /// Not in Low Power Mode, and not on an iPhone that is critically hot.
    private var mayDraft: Bool {
        let process = ProcessInfo.processInfo
        return Drafts.mayRun(at: process.thermalState, isLowPowerMode: process.isLowPowerModeEnabled)
    }

    /// Unlike the final text, a draft waits for nothing: not for the model, and not until the user comes back.
    private var draftPermission: Drafts.Permission {
        // Not `never`: between the tick and the end of the recording this is asked again, and the words must stay on
        // screen then.
        guard phase == .recording, !isStopRequested else { return .later }
        guard mayDraft else { return .never }
        guard !needsModel || library.readyModelID != nil else { return .later }
        return .now(isInFront: isActive)
    }

    // MARK: The live words test

    /// Call after the report of the text has gone out. Dictations without drafts are there to compare.
    private func addToLiveWordsTest(
        _ processor: DictationProcessor, cost: DictationCostRecorder, recorded: Duration,
        textAfterTick: Duration?, heatBefore: ProcessInfo.ThermalState
    ) {
        liveWordsTest.add(
            .init(
                modelID: needsModel ? library.readyModelID : nil, recorded: recorded,
                drafts: processor.draftSummary, textAfterTick: textAfterTick, heatBefore: heatBefore,
                heatAfter: ProcessInfo.processInfo.thermalState,
                isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled, memory: .current,
                highestMemory: ProcessMemory.highest, cost: cost.finish()))
    }

    // MARK: Waiting for the app or the user

    /// Returns when the condition is true or the task is cancelled.
    private func wait(until condition: () -> Bool) async {
        await withTaskCancellationHandler {
            while !condition(), !Task.isCancelled {
                await withCheckedContinuation { waiting.append($0) }
            }
        } onCancel: {
            Task { @MainActor in self.wake() }
        }
    }

    private func wake() {
        let resumed = waiting
        waiting = []
        for continuation in resumed { continuation.resume() }
    }

    /// The new time starts before the old one is given back, so that iOS never sees the app without any.
    private func takeBackgroundTime(_ name: String) {
        let old = backgroundTime
        backgroundTime = BackgroundTime(name)
        old?.end()
    }

    private func endBackgroundTime() {
        backgroundTime?.end()
        backgroundTime = nil
    }
}
