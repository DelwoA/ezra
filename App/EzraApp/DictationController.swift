import EzraAudio
import EzraFormatting
import EzraIPC
import EzraInference
import Foundation
import Observation

/// One dictation inside the app: record, transcribe, show.
@Observable
final class DictationController {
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
    private(set) var elapsed = Duration.zero
    /// The newest level is last.
    private(set) var levels = [Float](repeating: 0, count: levelCount)

    @ObservationIgnored private let recorder: DictationRecorder
    @ObservationIgnored private let processor: DictationProcessor
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let needsMicrophone: Bool
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var isStopRequested = false
    @ObservationIgnored private var isActive = true
    @ObservationIgnored private var leftDuringTranscription = false
    @ObservationIgnored private var whenActive: [CheckedContinuation<Void, Never>] = []

    /// True when the app has what it needs apart from the model, as with a made-up engine.
    let needsModel: Bool

    init(
        source: any AudioSource, engine: any SpeechEngine, settings: AppSettings, needsMicrophone: Bool = true
    ) {
        recorder = DictationRecorder(source: source)
        processor = DictationProcessor(engine: engine)
        self.settings = settings
        self.needsMicrophone = needsMicrophone
        needsModel = !(engine is FakeSpeechEngine)
    }

    var isBusy: Bool { phase == .recording || phase == .transcribing }

    func start() {
        guard work == nil else { return }
        work = Task {
            await run()
            work = nil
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

    private func run() async {
        if needsMicrophone, !(await MicrophoneSource.requestPermission()) {
            phase = .microphoneDenied
            return
        }
        elapsed = .zero
        levels = [Float](repeating: 0, count: Self.levelCount)
        phase = .recording
        do {
            let recording = try await record()
            phase = .transcribing
            let dictation = try await transcribe(recording.audio)
            phase = .finished(dictation, reachedLimit: recording.end == .limit)
        } catch is CancellationError {
            phase = .idle
        } catch {
            phase = .failed(message: UserMessage.text(for: error))
        }
    }

    private func record() async throws -> Recording {
        // A stream instead of a task for each update, so that updates stay in order.
        let (updates, continuation) = AsyncStream.makeStream(of: RecordingUpdate.self)
        isStopRequested = false
        let display = Task {
            for await update in updates {
                // The user stopped while the microphone was still starting, when there was nothing to stop.
                if isStopRequested { recorder.stop() }
                elapsed = update.duration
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
    private func transcribe(_ audio: PCM16kMono) async throws -> Dictation {
        let options: TranscriptFormatter.Options = settings.mode == .prompt ? .prompt : .dictation
        while true {
            await untilActive()
            leftDuringTranscription = false
            do {
                return try await processor.process(audio, formatter: TranscriptFormatter(options: options))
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
