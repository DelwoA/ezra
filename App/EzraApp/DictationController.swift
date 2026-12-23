import EzraAudio
import EzraFormatting
import EzraIPC
import EzraInference
import Foundation
import Observation
import UIKit

/// One dictation: record, transcribe, show. The app's own button and the keyboard both start it here.
@Observable
final class DictationController {
    /// A dictation that the keyboard asked for.
    struct Request: Equatable {
        let id: UUID
        let mode: DictationMode
    }

    /// What the keyboard needs to know about its request.
    enum Report {
        case recording
        case level(Float)
        case transcribing
        case finished(text: String)
        case failed(StatusRecord.Failure)
        case cancelled
    }

    enum Phase: Equatable {
        case idle
        case recording
        case transcribing
        case finished(Dictation, reachedLimit: Bool)
        case failed(message: String)
        /// The user refused the microphone. Only the Settings app can change that.
        case microphoneDenied
    }

    static let levelCount = 40

    private(set) var phase = Phase.idle
    /// The latest dictation's request. Nil if it was started in the app.
    private(set) var request: Request?
    private(set) var elapsed = Duration.zero
    /// The newest level is last.
    private(set) var levels = [Float](repeating: 0, count: levelCount)

    @ObservationIgnored private let recorder: DictationRecorder
    @ObservationIgnored private let engine: any SpeechEngine
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let library: ModelLibrary
    @ObservationIgnored private let glossary: GlossaryLibrary
    @ObservationIgnored private let session: SessionController
    @ObservationIgnored var onReport: ((UUID, Report) -> Void)?
    @ObservationIgnored private var work: Task<Void, Never>?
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
        glossary: GlossaryLibrary, needsMicrophone: Bool = true
    ) {
        recorder = DictationRecorder(source: session.source)
        self.session = session
        self.engine = engine
        self.settings = settings
        self.library = library
        self.glossary = glossary
        self.needsMicrophone = needsMicrophone
        needsModel = !(engine is FakeSpeechEngine)
    }

    var isBusy: Bool { phase == .recording || phase == .transcribing }

    /// The app's own button.
    func start() {
        guard work == nil else { return }
        run(nil)
    }

    /// The latest request wins, so a running dictation is discarded.
    func start(_ request: Request) {
        work?.cancel()
        run(request)
    }

    private func run(_ newRequest: Request?) {
        // Set now and not when the work starts, so that a stop or cancel that follows at once is not lost.
        request = newRequest
        isStopRequested = false
        let previous = work
        let next = Task {
            await previous?.value
            await run(for: newRequest)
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

    private func run(for request: Request?) async {
        // Not the property: a newer request may have replaced it, and must not get this one's reports.
        let report = { [onReport] (report: Report) in
            if let request { onReport?(request.id, report) }
        }
        guard !Task.isCancelled else { return report(.cancelled) }
        // First, because without a model there is no reason to ask for the microphone. A model that is still
        // loading is fine: the user can speak while it gets ready.
        guard !needsModel || library.hasUsableModel else {
            phase = .failed(
                message: String(
                    localized: "The speech model is not ready yet. Wait until it is prepared, then try again."
                ))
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
        levels = [Float](repeating: 0, count: Self.levelCount)
        phase = .recording
        let processor = DictationProcessor { [weak self] audio in
            guard let self else { throw CancellationError() }
            return try await transcribe(audio)
        }
        defer {
            processor.cancel()
            endBackgroundTime()
            session.endUse()
        }
        do {
            try session.beginUse()
            let recording = try await record(into: processor, report: report)
            // People tap Stop and swipe back at once. Without a session, this gives the work some time.
            backgroundTime = BackgroundTime()
            phase = .transcribing
            wake()
            report(.transcribing)
            let mode = request?.mode ?? settings.mode
            let dictation = try await processor.finish(
                formatter: TranscriptFormatter(
                    options: mode == .prompt ? .prompt : .dictation, glossary: glossary.glossary))
            phase = .finished(dictation, reachedLimit: recording.end == .limit)
            report(.finished(text: dictation.text))
        } catch is CancellationError {
            phase = .idle
            report(.cancelled)
        } catch {
            if error is AudioError { session.end(.interrupted) }
            phase = .failed(message: UserMessage.text(for: error))
            report(.failed(UserMessage.failure(for: error)))
        }
    }

    private func record(
        into processor: DictationProcessor, report: @escaping (Report) -> Void
    ) async throws -> Recording {
        // A stream instead of a task for each update, so that updates stay in order.
        let (updates, continuation) = AsyncStream.makeStream(of: RecordingUpdate.self)
        let display = Task {
            for await update in updates {
                // The user stopped while the microphone was still starting, when there was nothing to stop.
                if isStopRequested { recorder.stop() }
                if elapsed == .zero { report(.recording) }
                elapsed = update.duration
                report(.level(update.level))
                levels.removeFirst()
                levels.append(update.level)
            }
        }
        defer {
            continuation.finish()
            display.cancel()
        }
        return try await recorder.record {
            processor.append($0.samples)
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

    private func endBackgroundTime() {
        backgroundTime?.end()
        backgroundTime = nil
    }
}

/// Asks iOS for a few more seconds when the app leaves the screen.
private final class BackgroundTime {
    private var task = UIBackgroundTaskIdentifier.invalid

    init() {
        // iOS ends the app if this is still open when the time is up. Giving it back only pauses the app, and
        // the transcription goes on when the user returns.
        task = UIApplication.shared.beginBackgroundTask(withName: "transcription") { [weak self] in
            self?.end()
        }
    }

    func end() {
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }
}
