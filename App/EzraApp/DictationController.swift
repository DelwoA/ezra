import EzraAudio
import EzraFormatting
import EzraIPC
import EzraInference
import Foundation
import Observation

/// One dictation: record, transcribe, report. Only the keyboard starts one.
@Observable
final class DictationController {
    /// What the keyboard needs to know about its request.
    enum Report {
        case recording
        case level(Float)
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

    private(set) var phase = Phase.idle
    /// The latest one, also after it ended.
    private(set) var requestId: UUID?
    private(set) var elapsed = Duration.zero

    @ObservationIgnored private let recorder: DictationRecorder
    @ObservationIgnored private let engine: any SpeechEngine
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let library: ModelLibrary
    @ObservationIgnored private let glossary: GlossaryLibrary
    @ObservationIgnored private let session: SessionController
    @ObservationIgnored private let liveWordsTest: LiveWordsTest
    @ObservationIgnored var onReport: ((UUID, Report) -> Void)?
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
        glossary: GlossaryLibrary, liveWordsTest: LiveWordsTest, needsMicrophone: Bool = true
    ) {
        recorder = DictationRecorder(
            source: session.source, maximumDuration: .seconds(DictationLimit.duration))
        self.session = session
        self.engine = engine
        self.settings = settings
        self.library = library
        self.glossary = glossary
        self.liveWordsTest = liveWordsTest
        self.needsMicrophone = needsMicrophone
        needsModel = !(engine is FakeSpeechEngine)
    }

    /// From the request until its text is ready, or it failed or was cancelled.
    var isRunning: Bool { work != nil }

    /// The latest request wins, so a running dictation is discarded.
    ///
    /// - Parameter withWords: whether the keyboard was told to expect words.
    func start(_ newRequestId: UUID, withWords: Bool) {
        work?.cancel()
        // Set now and not when the work starts, so that a stop or cancel that follows at once is not lost.
        requestId = newRequestId
        isStopRequested = false
        // Nobody should see how the previous one ended.
        phase = .idle
        elapsed = .zero
        let previous = work
        let next = Task {
            await previous?.value
            await run(for: newRequestId, withWords: withWords)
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
            let recorded = try await record(into: processor, cost: cost, report: report)
            recording = recorded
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
        } catch is CancellationError {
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

    private func record(
        into processor: DictationProcessor, cost: DictationCostRecorder, report: @escaping (Report) -> Void
    ) async throws -> Recording {
        // A stream instead of a task for each update, so that updates stay in order.
        let (updates, continuation) = AsyncStream.makeStream(of: RecordingUpdate.self)
        let display = Task {
            for await update in updates {
                // The user stopped while the microphone was still starting, when there was nothing to stop.
                if isStopRequested { recorder.stop() }
                if elapsed == .zero { report(.recording) }
                elapsed = update.duration
                if let level = update.level { report(.level(level)) }
            }
        }
        defer {
            continuation.finish()
            display.cancel()
        }
        return try await recorder.record {
            processor.append($0.samples)
            cost.heard(recorded: $0.duration)
            continuation.yield($0)
        }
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

    /// Not in Low Power Mode, and not on a seriously hot iPhone.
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
