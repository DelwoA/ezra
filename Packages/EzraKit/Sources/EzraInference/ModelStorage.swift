import Foundation

/// The models on this phone, in the app's private container. The keyboard cannot see them.
///
///     <root>/installed/<model>/weights, tokenizer, installed.json
///     <root>/staging/<model>/weights, tokenizer, resume
///
/// A model reaches `installed` in one rename, after every file was verified.
public struct ModelStorage: Sendable {
    public enum State: Equatable, Sendable {
        case notInstalled
        /// A download was started. Bytes in unfinished files do not count.
        case partial(bytes: Int64)
        case installed(verifiedAt: Date)
        /// A file is gone or has changed size, or the app now ships another version of the model.
        case damaged
    }

    public enum StorageError: Error, Equatable {
        case notEnoughSpace(needed: Int64, available: Int64)
    }

    struct Receipt: Codable, Equatable {
        let weightsCommit: String
        let tokenizerCommit: String
        let verifiedAt: Date

        func matches(_ model: ModelCatalog.Model) -> Bool {
            weightsCommit == model.weights.commit && tokenizerCommit == model.tokenizer.commit
        }
    }

    /// Space to leave free. Core ML also stores its prepared copy of a model.
    static let reserve: Int64 = 500_000_000

    public let root: URL
    private let freeSpace: @Sendable (URL) throws -> Int64

    public init(root: URL, freeSpace: @escaping @Sendable (URL) throws -> Int64 = Self.systemFreeSpace) throws
    {
        self.root = root
        self.freeSpace = freeSpace
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = root
        try folder.setResourceValues(values)
    }

    public static func systemFreeSpace(at url: URL) throws -> Int64 {
        #if os(iOS)
            // Counts space that iOS frees on request, as it should for a download the user asked for.
            let key = URLResourceKey.volumeAvailableCapacityForImportantUsageKey
            if let free = try url.resourceValues(forKeys: [key]).volumeAvailableCapacityForImportantUsage,
                free > 0
            {
                return free
            }
        #endif
        return Int64(
            try url.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity ?? 0)
    }

    // MARK: Reading

    public func state(of model: ModelCatalog.Model) -> State {
        let folder = installedFolder(model.id)
        if FileManager.default.fileExists(atPath: folder.path) {
            guard let receipt = receipt(in: folder), receipt.matches(model),
                InstalledModel(model: model, folder: folder).hasAllFiles
            else { return .damaged }
            return .installed(verifiedAt: receipt.verifiedAt)
        }
        guard FileManager.default.fileExists(atPath: stagingFolder(model.id).path) else {
            return .notInstalled
        }
        return .partial(bytes: Self.size(of: stagingFolder(model.id)))
    }

    public func installedModel(_ model: ModelCatalog.Model) -> InstalledModel? {
        guard case .installed = state(of: model) else { return nil }
        return InstalledModel(model: model, folder: installedFolder(model.id))
    }

    /// Everything the models take up, unfinished downloads included.
    public func footprint() -> Int64 {
        Self.size(of: root)
    }

    // MARK: Changing

    /// Deletes the model and any unfinished download of it.
    public func delete(_ model: ModelCatalog.Model) throws {
        try Self.remove(installedFolder(model.id))
        try Self.remove(stagingFolder(model.id))
    }

    /// Makes the staging folder. An installed model that needs repair moves there, so that the files that
    /// are still good do not have to be downloaded again.
    func beginInstall(of model: ModelCatalog.Model) throws {
        let staging = stagingFolder(model.id)
        let installed = installedFolder(model.id)
        if !FileManager.default.fileExists(atPath: staging.path),
            FileManager.default.fileExists(atPath: installed.path)
        {
            try FileManager.default.createDirectory(
                at: staging.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: installed, to: staging)
        }
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
    }

    func requireSpace(for bytes: Int64) throws {
        let available = try freeSpace(root)
        let needed = bytes + Self.reserve
        guard available >= needed else {
            throw StorageError.notEnoughSpace(needed: needed, available: available)
        }
    }

    /// How much the user has to free before this model can be downloaded, or nil if there is enough space.
    /// Counts what an unfinished download already has.
    public func shortfall(for model: ModelCatalog.Model) -> Int64? {
        let saved: Int64 = if case .partial(let bytes) = state(of: model) { bytes } else { 0 }
        do {
            try requireSpace(for: max(model.downloadSize - saved, 0))
        } catch StorageError.notEnoughSpace(let needed, let available) {
            return needed - available
        } catch {
            // iOS did not say how much is free. The download finds out.
        }
        return nil
    }

    /// True if writing failed because the phone filled up, for example during a download.
    public static func isOutOfSpace(_ error: any Error) -> Bool {
        let error = error as NSError
        switch (error.domain, error.code) {
        case (NSCocoaErrorDomain, CocoaError.fileWriteOutOfSpace.rawValue),
            (NSPOSIXErrorDomain, Int(ENOSPC)), (NSPOSIXErrorDomain, Int(EDQUOT)):
            return true
        default:
            return (error.userInfo[NSUnderlyingErrorKey] as? any Error).map(isOutOfSpace) ?? false
        }
    }

    /// Moves a complete and verified download into place.
    func finishInstall(of model: ModelCatalog.Model, now: Date = .now) throws -> InstalledModel {
        let staging = stagingFolder(model.id)
        let installed = installedFolder(model.id)
        try Self.remove(staging.appending(path: Self.resumeFolder))
        let receipt = Receipt(
            weightsCommit: model.weights.commit, tokenizerCommit: model.tokenizer.commit, verifiedAt: now)
        try JSONEncoder().encode(receipt).write(
            to: staging.appending(path: Self.receiptName), options: .atomic)
        try FileManager.default.createDirectory(
            at: installed.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.remove(installed)
        try FileManager.default.moveItem(at: staging, to: installed)
        return InstalledModel(model: model, folder: installed)
    }

    // MARK: Paths

    static let resumeFolder = "resume"
    private static let receiptName = "installed.json"

    func installedFolder(_ id: String) -> URL { root.appending(path: "installed/\(id)") }
    func stagingFolder(_ id: String) -> URL { root.appending(path: "staging/\(id)") }

    private func receipt(in folder: URL) -> Receipt? {
        (try? Data(contentsOf: folder.appending(path: Self.receiptName)))
            .flatMap { try? JSONDecoder().decode(Receipt.self, from: $0) }
    }

    private static func remove(_ url: URL) throws {
        do {
            try FileManager.default.removeItem(at: url)
        } catch CocoaError.fileNoSuchFile {
            // Already gone.
        }
    }

    private static func size(of folder: URL) -> Int64 {
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey])
        var total: Int64 = 0
        while let file = files?.nextObject() as? URL {
            total += Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }
}

extension InstalledModel {
    /// Compares every byte with the manifest. Takes seconds. Concurrent, so that it never blocks the caller's
    /// actor.
    @concurrent func verifyAllFiles() async throws {
        for part in ModelCatalog.Part.allCases {
            for file in model[part].files {
                try FileVerifier.verify(
                    folder.appending(path: "\(part.rawValue)/\(file.path)"), against: file)
            }
        }
    }

    /// A quick look at names and sizes. `preflight` is the check to trust before loading.
    var hasAllFiles: Bool {
        ModelCatalog.Part.allCases.allSatisfy { part in
            model[part].files.allSatisfy { file in
                let url = folder.appending(path: "\(part.rawValue)/\(file.path)")
                return (try? FileVerifier.verifySize(of: url, against: file)) != nil
            }
        }
    }
}
