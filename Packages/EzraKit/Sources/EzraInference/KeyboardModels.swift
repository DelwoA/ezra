import EzraAudio
import EzraDictation
import Foundation

/// The copy of the active speech model that the keyboard reads. The keyboard cannot see the app's own files.
///
///     <root>/<model>/AudioEncoder.mlmodelc, TextDecoder.mlmodelc, ...
///
/// A copy takes no space of its own as long as both folders are on the same disk, which they are on an iPhone.
public struct KeyboardModels: Sendable {
    public enum CopyError: Error, Equatable {
        /// The keyboard's engine knows English alone.
        case onlyEnglish
    }

    /// The name of a copy that is not complete yet. The keyboard never looks for it.
    private static let unfinished = ".unfinished"

    private let root: URL

    public init(root: URL) { self.root = root }

    /// Whether the keyboard can use this model now. Compares names and sizes only.
    public func has(_ model: ModelCatalog.Model) -> Bool {
        model.weights.files.allSatisfy { file in
            let url = root.appending(path: "\(model.id)/\(file.path)")
            return (try? FileVerifier.verifySize(of: url, against: file)) != nil
        }
    }

    /// Puts the model where the keyboard finds it, and then deletes the others. Does nothing if it is there already.
    ///
    /// Stopping in the middle leaves the earlier copy or none, and the next call finishes it. Concurrent, so that it never
    /// blocks the caller's actor.
    @concurrent public func share(_ installed: InstalledModel) async throws {
        let model = installed.model
        guard model.languages == .english else { throw CopyError.onlyEnglish }
        let files = FileManager.default
        if !has(model) {
            try files.createDirectory(at: root, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var folder = root
            try folder.setResourceValues(values)
            let copy = root.appending(path: Self.unfinished)
            let place = root.appending(path: model.id)
            try? files.removeItem(at: copy)
            try files.copyItem(at: installed.modelFolder, to: copy)
            // Damaged, or of an earlier version of the app.
            if files.fileExists(atPath: place.path) { try files.removeItem(at: place) }
            try files.moveItem(at: copy, to: place)
        }
        removeAll(except: model.id)
    }

    /// Best effort: the keyboard asks only for the model that the app names.
    public func removeAll() { removeAll(except: nil) }

    private func removeAll(except kept: String?) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        for name in names where name != kept {
            try? FileManager.default.removeItem(at: root.appending(path: name))
        }
    }
}

/// The app's engine while the keyboard writes the dictations itself. A model is prepared once the keyboard can read it.
///
/// The app writes only what an earlier version has recorded and not written, and loads the model for itself only then.
public actor KeyboardSpeechEngine: SpeechEngine {
    private let copies: KeyboardModels
    private let engine: any SpeechEngine
    private var model: InstalledModel?
    private var isLoaded = false

    public init(copies: KeyboardModels, engine: any SpeechEngine) {
        self.copies = copies
        self.engine = engine
    }

    public func prepare(_ model: InstalledModel) async throws {
        if model != self.model { await letGo() }
        try await copies.share(model)
        self.model = model
    }

    public func transcribe(_ audio: PCM16kMono, options: TranscriptionOptions) async throws -> Transcript {
        guard let model else { throw SpeechEngineError.notPrepared }
        if !isLoaded {
            try await engine.prepare(model)
            isLoaded = true
        }
        return try await engine.transcribe(audio, options: options)
    }

    public func unload() async {
        await letGo()
        copies.removeAll()
    }

    private func letGo() async {
        model = nil
        guard isLoaded else { return }
        isLoaded = false
        await engine.unload()
    }
}
