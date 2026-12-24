import EzraFormatting
import Foundation
import Synchronization

public enum ModelLoadError: Error, Equatable {
    /// The last attempt to load this model ended the app. `allowRetry` permits another one.
    case endedTheAppBefore(modelID: String)
    case notEnoughMemory(needed: Int64, available: Int64)
}

/// Stops a model that is too big from closing the app again and again.
///
/// When a load takes too much memory, iOS ends the process and no error handler runs. So a marker file is
/// written before each load and deleted after it. A marker found at launch means that the load never returned.
/// Some other crash during a load leaves the same marker, which is why the user may try again.
public final class ModelLoadGuard: Sendable {
    struct Marker: Codable, Equatable {
        let modelID: String
        let osVersion: String
        let appBuild: String
        let startedAt: Date
    }

    /// The last load that worked. iOS keeps what Core ML prepared until the next update of iOS or of the app.
    /// It may also throw it away when the phone is short of storage or the app was not used for a while. Nothing
    /// tells the app about that.
    private struct Prepared: Codable {
        let modelID: String
        let osVersion: String
        /// Nil if a version of the app wrote this that did not know it yet.
        let installation: String?
    }

    /// Each kind of model has its own folder, so that a language model that ended the app never blocks speech.
    public enum Folder: String, CaseIterable, Sendable {
        case speech = "LoadGuard"
        case language = "LanguageModelLoadGuard"
    }

    private let directory: URL
    private let appBuild: String
    private let osVersion: String
    /// Where iOS put the app. It is another place after every update of the app.
    private let installation: String
    private let availableMemory: @Sendable () -> Int64?
    /// The app is not on screen. The lock also keeps the marker in one place while it moves.
    private let isPaused = Mutex(false)

    public init(
        directory: URL, appBuild: String,
        osVersion: String = ProcessInfo.processInfo.operatingSystemVersionString,
        installation: String = Bundle.main.bundlePath,
        availableMemory: @escaping @Sendable () -> Int64? = ModelLoadGuard.systemAvailableMemory
    ) throws {
        self.directory = directory
        self.appBuild = appBuild
        self.osVersion = osVersion
        self.installation = installation
        self.availableMemory = availableMemory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// Nil where there is no limit to read: on a Mac, and in the Simulator.
    public static func systemAvailableMemory() -> Int64? {
        #if os(iOS) && !targetEnvironment(simulator)
            Int64(ProcessMemory.current.left)
        #else
            nil
        #endif
    }

    /// Call once at launch, before any load. Turns a marker that was left behind into a lasting flag.
    public func recoverAtLaunch() throws {
        try? FileManager.default.removeItem(at: pausedFile)
        guard let data = try? Data(contentsOf: markerFile) else { return }
        if let marker = try? JSONDecoder().decode(Marker.self, from: data) {
            try save(interrupted().filter { $0.modelID != marker.modelID } + [marker])
        }
        // Last, so that a crash here repeats the step instead of losing it.
        try FileManager.default.removeItem(at: markerFile)
    }

    /// Call when the app leaves the screen. iOS can end it there for reasons that say nothing about the model: the
    /// user changes Full Access or the microphone in Settings, or swipes the app away. This holds for a load that
    /// runs and for one that starts later, as when a download ends in the background.
    public func pause() {
        isPaused.withLock {
            $0 = true
            try? FileManager.default.moveItem(at: markerFile, to: pausedFile)
        }
    }

    /// Call when the app is back. From here on, a sudden end during a load counts again.
    public func resume() {
        isPaused.withLock {
            $0 = false
            try? FileManager.default.moveItem(at: pausedFile, to: markerFile)
        }
    }

    /// The models that must not load until the user says so.
    public func interruptedModelIDs() -> Set<String> {
        Set(interrupted().map(\.modelID))
    }

    public func allowRetry(modelID: String) throws {
        try save(interrupted().filter { $0.modelID != modelID })
    }

    /// Runs one load inside the marker. The caller must not run two loads at once.
    public func load(_ model: InstalledModel, with engine: any SpeechEngine) async throws {
        try await load(model.model, in: model.folder, needing: model.model.estimatedPeakMemory) {
            try await engine.prepare(model)
        }
    }

    /// The same for a model of any kind. `work` is the load, and whatever else could take too much memory.
    /// - Parameter needed: the most memory that `work` takes, in bytes.
    public func load<Result: Sendable>(
        _ model: some DownloadableModel, in folder: URL, needing needed: Int64,
        work: @Sendable () async throws -> Result
    ) async throws -> Result {
        let id = model.id
        guard !interruptedModelIDs().contains(id) else { throw ModelLoadError.endedTheAppBefore(modelID: id) }
        if let available = availableMemory(), available < needed {
            throw ModelLoadError.notEnoughMemory(needed: needed, available: available)
        }
        // An update of iOS rewrites much of the storage, and the next load is the expensive one anyway.
        if isFirstLoadAfterIOSUpdate(modelID: id) { try await model.verifyAllFiles(in: folder) }
        let marker = Marker(
            modelID: id, osVersion: osVersion, appBuild: appBuild, startedAt: .now)
        let data = try JSONEncoder().encode(marker)
        try isPaused.withLock { try data.write(to: $0 ? pausedFile : markerFile, options: .atomic) }
        defer {
            isPaused.withLock { _ in
                try? FileManager.default.removeItem(at: pausedFile)
                try? FileManager.default.removeItem(at: markerFile)
            }
        }
        let result = try await work()
        // Best effort: without it, the next load only counts as a slow one again.
        try? JSONEncoder().encode(Prepared(modelID: id, osVersion: osVersion, installation: installation))
            .write(to: preparedFile, options: .atomic)
        return result
    }

    /// True if Core ML still has to prepare this model for the phone's chip, which can take minutes and a lot
    /// of memory. That is so for a new model, and after an update of iOS or of the app. It must not happen during
    /// a dictation.
    public func needsLongPreparation(modelID: String) -> Bool {
        prepared()?.modelID != modelID || isFirstLoadAfterUpdate(modelID: modelID)
    }

    /// True if this model worked before the last update of iOS or of the app.
    public func isFirstLoadAfterUpdate(modelID: String) -> Bool {
        guard let prepared = prepared(), prepared.modelID == modelID else { return false }
        return prepared.osVersion != osVersion || prepared.installation != installation
    }

    private func isFirstLoadAfterIOSUpdate(modelID: String) -> Bool {
        guard let prepared = prepared(), prepared.modelID == modelID else { return false }
        return prepared.osVersion != osVersion
    }

    private var preparedFile: URL { directory.appending(path: "prepared.json") }

    private func prepared() -> Prepared? {
        (try? Data(contentsOf: preparedFile)).flatMap { try? JSONDecoder().decode(Prepared.self, from: $0) }
    }

    var markerFile: URL { directory.appending(path: "loading.json") }
    /// The marker while the app is not on screen.
    private var pausedFile: URL { directory.appending(path: "paused.json") }
    private var interruptedFile: URL { directory.appending(path: "interrupted.json") }

    private func interrupted() -> [Marker] {
        (try? Data(contentsOf: interruptedFile)).flatMap {
            try? JSONDecoder().decode([Marker].self, from: $0)
        } ?? []
    }

    private func save(_ markers: [Marker]) throws {
        try JSONEncoder().encode(markers).write(to: interruptedFile, options: .atomic)
    }
}

/// What to do with the user's chosen model when the app opens.
public enum LoadPlan: Equatable, Sendable {
    case load(modelID: String)
    /// The chosen model ended the app, and this smaller one is already installed.
    case fallBack(from: String, to: String)
    /// The chosen model ended the app. `suggestion` is a smaller one to download, if there is any.
    case blocked(modelID: String, suggestion: String?)
    case chooseModel

    public init(
        activeID: String?, installedIDs: Set<String>, interruptedIDs: Set<String>, catalog: ModelCatalog
    ) {
        guard let activeID, let active = catalog.model(id: activeID), installedIDs.contains(activeID) else {
            self = .chooseModel
            return
        }
        guard interruptedIDs.contains(activeID) else {
            self = .load(modelID: activeID)
            return
        }
        let smaller = sequence(first: active, next: catalog.fallback(for:)).dropFirst()
            .map(\.id).filter { !interruptedIDs.contains($0) }
        if let installed = smaller.first(where: installedIDs.contains) {
            self = .fallBack(from: activeID, to: installed)
        } else {
            self = .blocked(modelID: activeID, suggestion: smaller.first)
        }
    }
}
