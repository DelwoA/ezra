import EzraInference
import Foundation
import Observation

/// The models on this phone: downloads, the active model, and whether the engine is ready.
@Observable
final class ModelLibrary {
    enum EngineState: Equatable {
        case idle
        /// The first time takes longest, because iOS prepares the model for this phone's chip.
        case preparing(modelID: String)
        case ready(modelID: String)
        case failed(modelID: String, message: String)
    }

    /// A model ended the app while it loaded.
    struct CrashNotice: Equatable {
        let modelID: String
        /// Already in use instead.
        var replacementID: String?
        /// Could be downloaded instead.
        var suggestionID: String?
    }

    let catalog: ModelCatalog
    let device: Device
    private(set) var states: [String: ModelStorage.State] = [:]
    private(set) var downloads: [String: InstallProgress] = [:]
    private(set) var downloadErrors: [String: String] = [:]
    /// How much space the user has to free before each model can be downloaded.
    private(set) var shortfalls: [String: Int64] = [:]
    private(set) var footprint: Int64 = 0
    private(set) var engineState = EngineState.idle
    private(set) var crashNotice: CrashNotice?

    /// Runs before each load. It returns once nothing else holds the memory that the model needs.
    @ObservationIgnored var beforeLoad: (() async -> Void)?
    @ObservationIgnored private let storage: ModelStorage
    @ObservationIgnored private let downloader: ModelDownloader
    @ObservationIgnored private let loadGuard: ModelLoadGuard
    @ObservationIgnored private let engine: any SpeechEngine
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var installs: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var hasOpened = false
    @ObservationIgnored private var backgroundCompletion: (() -> Void)?

    init(
        catalog: ModelCatalog, device: Device, storage: ModelStorage, downloader: ModelDownloader,
        loadGuard: ModelLoadGuard, engine: any SpeechEngine, settings: AppSettings
    ) {
        self.catalog = catalog
        self.device = device
        self.storage = storage
        self.downloader = downloader
        self.loadGuard = loadGuard
        self.engine = engine
        self.settings = settings
        refresh()
    }

    var recommended: ModelCatalog.Model? { catalog.model(id: device.recommendedModelID) }
    var readyModelID: String? { if case .ready(let id) = engineState { id } else { nil } }

    /// True while a model is loaded or loading. Recording may start before a normal load ends, but not while
    /// iOS prepares the model for minutes, as after an update.
    var hasUsableModel: Bool {
        switch engineState {
        case .ready: true
        case .preparing: !isLongPreparation
        case .idle, .failed: false
        }
    }
    private(set) var isLongPreparation = false
    /// The long preparation comes from an update of iOS or of the app, and not from a new model.
    private(set) var isAfterUpdate = false

    /// Returns once the active model can transcribe.
    func waitUntilReady() async throws {
        while case .preparing = engineState {
            await loading?.value
            try Task.checkCancellation()
        }
        guard readyModelID != nil else { throw SpeechEngineError.notPrepared }
    }

    /// Of all running downloads together.
    var downloadFraction: Double {
        let total = downloads.values.reduce(0) { $0 + $1.totalBytes }
        let completed = downloads.values.reduce(0) { $0 + $1.completedBytes }
        return total == 0 ? 0 : Double(completed) / Double(total)
    }

    func name(of id: String) -> String {
        guard let model = catalog.model(id: id) else { return id }
        return model.languages == .english
            ? String(localized: "\(model.name) (English)") : String(localized: "\(model.name) (Multilingual)")
    }

    /// Call when the app comes to the foreground. After a launch, the active model loads here.
    func open() {
        loadGuard.resume()
        refresh()
        guard !hasOpened else { return }
        hasOpened = true
        applyLoadPlan()
        Task { await continueRunningDownloads() }
    }

    /// Call when the app leaves the screen. A download that ends meanwhile still loads its model.
    func leave() { loadGuard.pause() }

    // MARK: Downloads

    /// Starts, continues or repairs a model.
    func download(_ model: ModelCatalog.Model) {
        guard installs[model.id] == nil else { return }
        downloadErrors[model.id] = nil
        downloads[model.id] = InstallProgress(completedBytes: 0, totalBytes: model.downloadSize)
        installs[model.id] = Task {
            do {
                let installer = ModelInstaller(storage: storage, transport: downloader)
                try await installer.install(model, showing: { self.downloads[model.id] = $0 })
                finished(model)
            } catch is CancellationError {
                // The user paused it. The row shows how to continue.
            } catch {
                downloadErrors[model.id] = UserMessage.text(for: error)
            }
            downloads[model.id] = nil
            installs[model.id] = nil
            refresh()
        }
    }

    /// Stops the download and keeps what has arrived.
    func pauseDownload(_ model: ModelCatalog.Model) {
        installs[model.id]?.cancel()
    }

    /// Stops the first download of a model and deletes what has arrived.
    func cancelDownload(_ model: ModelCatalog.Model) {
        guard let install = installs[model.id] else { return }
        install.cancel()
        Task {
            await install.value
            // Not if the user started it again, or if it was done just before.
            guard installs[model.id] == nil, case .partial = states[model.id] else { return }
            delete(model)
        }
    }

    /// False for a repair, where there is an older download that must not be lost.
    func canCancelDownload(_ model: ModelCatalog.Model) -> Bool {
        switch states[model.id] {
        case .notInstalled, .partial, nil: true
        case .damaged, .installed: false
        }
    }

    private func finished(_ model: ModelCatalog.Model) {
        refresh()
        let isWanted =
            settings.activeModelID == nil || settings.activeModelID == model.id
            || crashNotice?.suggestionID == model.id
        if isWanted { select(model) }
    }

    /// iOS may still be downloading for an earlier launch of the app. Follow those downloads again.
    private func continueRunningDownloads() async {
        for model in catalog.models {
            guard case .partial = states[model.id],
                await downloader.hasRunningTasks(under: "staging/\(model.id)/")
            else { continue }
            download(model)
        }
    }

    /// iOS woke the app to hand over finished files, and waits for `completion`.
    func handleBackgroundEvents(completion: @escaping () -> Void) {
        backgroundCompletion = completion
        downloader.setBackgroundEventsHandler { [weak self] in
            Task { @MainActor in
                self?.backgroundCompletion?()
                self?.backgroundCompletion = nil
            }
        }
    }

    // MARK: Using models

    func select(_ model: ModelCatalog.Model) {
        settings.activeModelID = model.id
        crashNotice = nil
        applyLoadPlan()
    }

    func delete(_ model: ModelCatalog.Model) {
        do {
            if settings.activeModelID == model.id {
                settings.activeModelID = nil
                replaceLoad { [engine] in await engine.unload() }
                engineState = .idle
            }
            try storage.delete(model)
            try loadGuard.allowRetry(modelID: model.id)
            if crashNotice?.modelID == model.id { crashNotice = nil }
            downloadErrors[model.id] = nil
        } catch {
            downloadErrors[model.id] = UserMessage.text(for: error)
        }
        refresh()
    }

    /// The user wants the model that ended the app after all.
    func retryAfterCrash() {
        guard let notice = crashNotice, let model = catalog.model(id: notice.modelID) else { return }
        do {
            try loadGuard.allowRetry(modelID: model.id)
            select(model)
        } catch {
            engineState = .failed(modelID: model.id, message: UserMessage.text(for: error))
        }
    }

    func dismissCrashNotice() {
        crashNotice = nil
    }

    private func applyLoadPlan() {
        let installed = catalog.models.filter { storage.installedModel($0) != nil }.map(\.id)
        let plan = LoadPlan(
            activeID: settings.activeModelID, installedIDs: Set(installed),
            interruptedIDs: loadGuard.interruptedModelIDs(), catalog: catalog)
        switch plan {
        case .load(let id):
            load(id)
        case .fallBack(let from, let to):
            crashNotice = CrashNotice(modelID: from, replacementID: to)
            settings.activeModelID = to
            load(to)
        case .blocked(let id, let suggestion):
            crashNotice = CrashNotice(modelID: id, suggestionID: suggestion)
            engineState = .idle
        case .chooseModel:
            engineState = .idle
        }
    }

    private func load(_ id: String) {
        guard readyModelID != id, let model = catalog.model(id: id),
            let installed = storage.installedModel(model)
        else { return }
        isLongPreparation = loadGuard.needsLongPreparation(modelID: id)
        isAfterUpdate = loadGuard.isFirstLoadAfterUpdate(modelID: id)
        engineState = .preparing(modelID: id)
        replaceLoad { [weak self, loadGuard, engine] in
            // The user may have chosen another model while the previous one was loading.
            guard let self, engineState == .preparing(modelID: id) else { return }
            await beforeLoad?()
            guard engineState == .preparing(modelID: id) else { return }
            let result: EngineState
            do {
                try await loadGuard.load(installed, with: engine)
                result = .ready(modelID: id)
            } catch {
                result = .failed(modelID: id, message: UserMessage.text(for: error))
            }
            if engineState == .preparing(modelID: id) { engineState = result }
        }
    }

    /// One at a time: two models do not fit in memory, and Core ML cannot stop a load that has started.
    private func replaceLoad(with work: @escaping () async -> Void) {
        let previous = loading
        loading = Task {
            await previous?.value
            await work()
        }
    }

    /// Call when files changed. The language model of the test page is in the same storage.
    func refresh() {
        states = Dictionary(uniqueKeysWithValues: catalog.models.map { ($0.id, storage.state(of: $0)) })
        shortfalls = catalog.models.reduce(into: [:]) { result, model in
            if case .installed = states[model.id] { return }
            result[model.id] = storage.shortfall(for: model)
        }
        footprint = storage.footprint()
    }
}

extension ModelInstaller {
    /// Shows the progress on the main actor, in order. Nothing more is shown after this returns.
    func install(
        _ model: some DownloadableModel, showing show: @escaping (InstallProgress) -> Void
    ) async throws {
        let (updates, continuation) = AsyncStream.makeStream(
            of: InstallProgress.self, bufferingPolicy: .bufferingNewest(1))
        let display = Task { for await update in updates { show(update) } }
        let result: Result<Void, any Error>
        do {
            result = .success(try await install(model, progress: { continuation.yield($0) }))
        } catch {
            result = .failure(error)
        }
        continuation.finish()
        await display.value
        try result.get()
    }
}
