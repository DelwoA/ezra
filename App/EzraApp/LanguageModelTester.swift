import EzraAudio
import EzraFormatting
import EzraInference
import EzraLlama
import Foundation
import Observation
import UIKit

/// The language model of the test page: its download, and the test itself. Nothing else in the app uses this model.
///
/// It lives as long as the app, so a test or a download goes on when the user looks at another page.
@Observable
final class LanguageModelTester {
    struct Step: Equatable {
        let unit: ComputeUnit
        let sentence: Int
    }

    /// Why the test cannot start now.
    enum Obstacle {
        /// The Simulator has no engine.
        case noEngine
        case dictation
        /// Loading two models at once takes the most memory.
        case speechModelLoading
    }

    let model: LanguageModel
    private(set) var state = ModelStorage.State.notInstalled
    private(set) var download: InstallProgress?
    private(set) var downloadError: String?
    /// Nil until the first sentence starts.
    private(set) var step: Step?
    private(set) var isRunning = false
    private(set) var stopReason: LanguageModelTestReport.End?
    private(set) var testError: String?
    /// The last test never came back, most likely because iOS ended the app.
    private(set) var endedTheApp = false

    @ObservationIgnored private let storage: ModelStorage
    @ObservationIgnored private let downloader: ModelDownloader
    @ObservationIgnored private let loadGuard: ModelLoadGuard
    @ObservationIgnored private let engine: any LanguageModelEngine
    @ObservationIgnored private let memoryAtAppStart: ProcessMemory
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let library: ModelLibrary
    @ObservationIgnored private let dictation: DictationController
    @ObservationIgnored private let session: SessionController
    @ObservationIgnored private var install: Task<Void, Never>?
    @ObservationIgnored private var test: Task<Void, Never>?
    @ObservationIgnored private var hasOpened = false

    init(
        model: LanguageModel, storage: ModelStorage, downloader: ModelDownloader, loadGuard: ModelLoadGuard,
        engine: any LanguageModelEngine, memoryAtAppStart: ProcessMemory, settings: AppSettings,
        library: ModelLibrary, dictation: DictationController, session: SessionController
    ) {
        self.model = model
        self.storage = storage
        self.downloader = downloader
        self.loadGuard = loadGuard
        self.engine = engine
        self.memoryAtAppStart = memoryAtAppStart
        self.settings = settings
        self.library = library
        self.dictation = dictation
        self.session = session
    }

    /// Call when the app comes to the screen.
    func open() {
        refresh()
        guard !hasOpened else { return }
        hasOpened = true
        endedTheApp = loadGuard.interruptedModelIDs().contains(model.id)
        // iOS may still be downloading for an earlier launch of the app.
        guard case .partial = state else { return }
        Task {
            if await downloader.hasRunningTasks(under: "staging/\(model.id)/") { startDownload() }
        }
    }

    private func refresh() {
        state = storage.state(of: model)
    }

    // MARK: The model

    /// Starts, continues or repairs the download.
    func startDownload() {
        guard install == nil, !isRunning else { return }
        downloadError = nil
        download = InstallProgress(completedBytes: 0, totalBytes: model.downloadSize)
        install = Task {
            do {
                let installer = ModelInstaller(storage: storage, transport: downloader)
                try await installer.install(model, showing: { self.download = $0 })
            } catch is CancellationError {
                // The user paused it.
            } catch {
                downloadError = UserMessage.text(for: error)
            }
            download = nil
            install = nil
            refresh()
            // The storage figure on the Models page counts this file too.
            library.refresh()
        }
    }

    /// Keeps what has arrived.
    func pauseDownload() {
        install?.cancel()
    }

    func delete() {
        // A test reads the file until it ends.
        guard install == nil, !isRunning else { return }
        downloadError = nil
        testError = nil
        do {
            try storage.delete(model)
            try loadGuard.allowRetry(modelID: model.id)
            endedTheApp = false
        } catch {
            downloadError = UserMessage.text(for: error)
        }
        refresh()
        library.refresh()
    }

    // MARK: The test

    var obstacle: Obstacle? {
        if !LlamaBuild.isAvailable { return .noEngine }
        if dictation.isRunning { return .dictation }
        if case .preparing = library.engineState { return .speechModelLoading }
        return nil
    }

    var hasSpeechModel: Bool { library.readyModelID != nil }

    /// Does nothing if a test runs already.
    func start() {
        guard !isRunning, obstacle == nil, let folder = storage.folder(of: model) else { return }
        testError = nil
        do {
            // The user saw that the last test ended the app, and wants to try again.
            try loadGuard.allowRetry(modelID: model.id)
        } catch {
            testError = UserMessage.text(for: error)
            return
        }
        endedTheApp = false
        isRunning = true
        let setup = LanguageModelTestReport.Setup(
            startedAt: .now, device: Hardware.identifier,
            system: "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)", app: AppVersion.full,
            engine: LlamaBuild.name, processorFeatures: LlamaBuild.processorFeatures,
            speechModelID: library.readyModelID, isMicrophoneOn: session.isActive,
            memoryAtAppStart: memoryAtAppStart)
        let work = LanguageModelTest(model: model, folder: folder, engine: engine, loadGuard: loadGuard)
        test = Task {
            // If the user leaves, the engine still needs seconds to stop. A paused app that holds the model would be
            // one of the first that iOS closes, and the next launch would blame the memory.
            let backgroundTime = BackgroundTime("language model test")
            // The test ends when the screen locks, and nobody touches it meanwhile.
            UIApplication.shared.isIdleTimerDisabled = true
            do {
                var report = try await work.run(setup: setup) { [weak self] in await self?.show($0) }
                if report.end != .done, let stopReason { report.end = stopReason }
                save(report)
            } catch is CancellationError {
                // Stopped before it began.
            } catch {
                testError = Self.message(for: error)
            }
            UIApplication.shared.isIdleTimerDisabled = false
            isRunning = false
            stopReason = nil
            step = nil
            backgroundTime.end()
        }
    }

    func stop(_ reason: LanguageModelTestReport.End) {
        guard isRunning, stopReason == nil else { return }
        stopReason = reason
        test?.cancel()
    }

    /// Call when `obstacle` changes. A dictation must not compete with the test.
    func makeWayForDictation() {
        if obstacle == .dictation { stop(.dictationStarted) }
    }

    /// Returns once the language model has left memory. A speech model that loads beside it could be refused, or
    /// could end the app.
    func makeWayForSpeechModel() async {
        stop(.speechModelLoading)
        await test?.value
    }

    private func show(_ event: LanguageModelTest.Event) {
        switch event {
        case .running(let unit, let sentence): step = Step(unit: unit, sentence: sentence)
        case .measured(let report): save(report)
        }
    }

    /// A test that was stopped before its first answer must not replace the last result.
    private func save(_ report: LanguageModelTestReport) {
        guard report.runs.contains(where: { !$0.answers.isEmpty || $0.outcome != .stopped }) else { return }
        settings.languageModelReport = report.text
    }

    private static func message(for error: any Error) -> String {
        guard case ModelLoadError.notEnoughMemory(let needed, let available) = error else {
            return UserMessage.text(for: error)
        }
        let style = ByteCountFormatStyle(style: .memory)
        return String(
            localized:
                "There is not enough free memory. The test needs \(needed.formatted(style)), and iOS leaves this app \(available.formatted(style)). Choose a smaller speech model and try again."
        )
    }
}
