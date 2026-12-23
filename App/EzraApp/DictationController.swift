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
    @ObservationIgnored private let processor: DictationProcessor
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let library: ModelLibrary
    @ObservationIgnored private let glossary: GlossaryLibrary
    @ObservationIgnored var onReport: ((UUID, Report) -> Void)?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var isStopRequested = false
    @ObservationIgnored private var isActive = true
    @ObservationIgnored private var leftDuringTranscription = false
    @ObservationIgnored private var whenActive: [CheckedContinuation<Void, Never>] = []

    /// True when the app has what it needs apart from the model, as with a made-up engine.
    let needsModel: Bool
    let needsMicrophone: Bool

    init(
        source: any AudioSource, engine: any SpeechEngine, settings: AppSettings, library: ModelLibrary,
        glossary: GlossaryLibrary, needsMicrophone: Bool = true
    ) {
        recorder = DictationRecorder(source: source)
        processor = DictationProcessor(engine: engine)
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

    /// Without a session, iOS stops the microphone when the app leaves the screen. Keep what was said.
    func setActive(_ active: Bool) {
        isActive = active
        if active {
            for continuation in whenActive { continuation.resume() }
            whenActive = []
        } else {
            leftDuringTranscription = true
            if phase == .recording { stop() }
        }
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
            phase = .failed(message: String(localized: "There is no speech model yet. Choose one in Models."))
            return report(.failed(.modelMissing))
        }
        if needsMicrophone, !(await MicrophoneSource.requestPermission()) {
            phase = .microphoneDenied
            return report(.failed(.microphoneDenied))
        }
        elapsed = .zero
        levels = [Float](repeating: 0, count: Self.levelCount)
        phase = .recording
        do {
            // A link may just have opened the app, and iOS allows the microphone only once it is active.
            await untilActive()
            let recording = try await record(report: report)
            phase = .transcribing
            report(.transcribing)
            let dictation = try await transcribe(recording.audio, mode: request?.mode ?? settings.mode)
            phase = .finished(dictation, reachedLimit: recording.end == .limit)
            report(.finished(text: dictation.text))
        } catch is CancellationError {
            phase = .idle
            report(.cancelled)
        } catch {
            phase = .failed(message: UserMessage.text(for: error))
            report(.failed(UserMessage.failure(for: error)))
        }
    }

    private func record(report: @escaping (Report) -> Void) async throws -> Recording {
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
        return try await recorder.record { continuation.yield($0) }
    }

    /// iOS does not let the app use the Neural Engine in the background. If the user leaves, the work can
    /// fail, so it runs again when they come back.
    private func transcribe(_ audio: PCM16kMono, mode: DictationMode) async throws -> Dictation {
        let formatter = TranscriptFormatter(
            options: mode == .prompt ? .prompt : .dictation, glossary: glossary.glossary)
        // People tap Stop and swipe back at once. This gives the work some time to finish.
        let time = BackgroundTime()
        defer { time.end() }
        if needsModel { try await library.waitUntilReady() }
        while true {
            await untilActive()
            leftDuringTranscription = false
            do {
                return try await processor.process(audio, formatter: formatter)
            } catch  where leftDuringTranscription && !Task.isCancelled && !(error is DictationError) {
                continue
            }
        }
    }

    private func untilActive() async {
        guard !isActive else { return }
        await withCheckedContinuation { whenActive.append($0) }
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
