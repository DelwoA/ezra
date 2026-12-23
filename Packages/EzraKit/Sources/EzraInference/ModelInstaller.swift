import Foundation
import Synchronization

/// One file to fetch. The paths are relative, because the app's container moves between launches while a
/// background download goes on.
public struct FileRequest: Codable, Hashable, Sendable {
    /// Below the server's address.
    public let remotePath: String
    /// Below the storage root.
    public let destination: String
    /// Where to keep what is needed to continue later. Below the storage root.
    public let resumeData: String
}

/// Fetches one file. The caller checks its content.
public protocol FileTransport: Sendable {
    /// Returns when the file is at its destination. Cancelling keeps what is needed to continue.
    /// `progress` gets the bytes of this file so far.
    func download(_ request: FileRequest, progress: @escaping @Sendable (Int64) -> Void) async throws
}

public struct InstallProgress: Equatable, Sendable {
    public let completedBytes: Int64
    public let totalBytes: Int64

    public init(completedBytes: Int64, totalBytes: Int64) {
        self.completedBytes = completedBytes
        self.totalBytes = totalBytes
    }

    public var fraction: Double { totalBytes == 0 ? 0 : Double(completedBytes) / Double(totalBytes) }
    /// Every byte is here, and the last files are being checked.
    public var isVerifying: Bool { completedBytes >= totalBytes }
}

/// Downloads, verifies and installs a model. Running it again continues an unfinished download, and repairs
/// a damaged model by fetching only its bad files.
public struct ModelInstaller: Sendable {
    private struct Item: Sendable {
        let part: ModelCatalog.Part
        let source: ModelCatalog.Source
        let file: ModelCatalog.File

        var name: String { "\(part.rawValue)/\(file.path)" }
    }

    private let storage: ModelStorage
    private let transport: any FileTransport

    public init(storage: ModelStorage, transport: any FileTransport) {
        self.storage = storage
        self.transport = transport
    }

    @discardableResult
    public func install(
        _ model: ModelCatalog.Model, progress: @escaping @Sendable (InstallProgress) -> Void = { _ in }
    ) async throws -> InstalledModel {
        // Before anything is written, so that a full phone is not left with an empty, "paused" download.
        if storage.state(of: model) == .notInstalled { try storage.requireSpace(for: model.downloadSize) }
        try storage.beginInstall(of: model)
        let staging = storage.stagingFolder(model.id)
        let items = ModelCatalog.Part.allCases.flatMap { part in
            model[part].files.map { Item(part: part, source: model[part], file: $0) }
        }

        var missing: [Item] = []
        for item in items where try await !Self.keepIfGood(item, in: staging) { missing.append(item) }

        let missingBytes = missing.reduce(0) { $0 + $1.file.size }
        try storage.requireSpace(for: missingBytes)

        let total = model.downloadSize
        let counter = ByteCounter(done: total - missingBytes) {
            progress(InstallProgress(completedBytes: min($0, total), totalBytes: total))
        }
        try await withThrowingTaskGroup(of: Void.self) { group in
            // All at once, so that iOS can finish the whole download while the app is suspended.
            for item in missing {
                group.addTask {
                    let request = Self.request(for: item, model: model.id)
                    try await transport.download(request) { counter.set($0, for: item.name) }
                    let url = staging.appending(path: item.name)
                    do {
                        try FileVerifier.verify(url, against: item.file)
                    } catch let error as ModelFileError {
                        try? FileManager.default.removeItem(at: url)
                        throw error
                    }
                    counter.set(item.file.size, for: item.name)
                }
            }
            try await group.waitForAll()
        }
        try Task.checkCancellation()
        return try storage.finishInstall(of: model)
    }

    /// Checks a file from an earlier attempt, and deletes it if it is bad.
    /// Concurrent, so that hashing never runs on the caller's actor.
    @concurrent private static func keepIfGood(_ item: Item, in staging: URL) async throws -> Bool {
        let url = staging.appending(path: item.name)
        do {
            try FileVerifier.verify(url, against: item.file)
            return true
        } catch ModelFileError.missing {
            return false
        } catch is ModelFileError {
            try FileManager.default.removeItem(at: url)
            return false
        }
    }

    private static func request(for item: Item, model: String) -> FileRequest {
        let source = item.source
        let path = [source.folder, item.file.path].filter { !$0.isEmpty }.joined(separator: "/")
        return FileRequest(
            remotePath: "\(source.repository)/resolve/\(source.commit)/\(path)",
            destination: "staging/\(model)/\(item.name)",
            resumeData: "staging/\(model)/\(ModelStorage.resumeFolder)/\(item.name)")
    }
}

/// Adds up the progress of files that arrive at the same time.
private final class ByteCounter: Sendable {
    private let files = Mutex<[String: Int64]>([:])
    private let done: Int64
    private let report: @Sendable (Int64) -> Void

    init(done: Int64, report: @escaping @Sendable (Int64) -> Void) {
        self.done = done
        self.report = report
        report(done)
    }

    func set(_ bytes: Int64, for file: String) {
        // Reported inside the lock, so that totals arrive in order.
        files.withLock {
            $0[file] = bytes
            report(done + $0.values.reduce(0, +))
        }
    }
}
