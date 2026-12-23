import Foundation

/// Where the IPC files are, and how they are read and written.
///
/// Internal on purpose: a process uses `HostStore` or `KeyboardStore`, which offer only the writes that
/// process is allowed to make.
struct IPCFiles: Sendable {
    let root: URL

    var intent: URL { root.appending(path: "intent.json") }
    var status: URL { root.appending(path: "status.json") }
    var keyboardSeen: URL { root.appending(path: "keyboard-seen.json") }
    var results: URL { root.appending(path: "results", directoryHint: .isDirectory) }
    var receipts: URL { root.appending(path: "receipts", directoryHint: .isDirectory) }

    func result(_ id: UUID) -> URL { results.appending(path: "\(id.uuidString).json") }
    func receipt(_ id: UUID) -> URL { receipts.appending(path: "\(id.uuidString).json") }

    /// Returns nil when the file does not exist or has a version this build does not know.
    /// Throws when the file exists but cannot be read, because that is a bug and not an expected state.
    func read<Record: IPCRecord>(_ type: Record.Type, at url: URL) throws -> Record? {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
        let decoder = JSONDecoder()
        guard try decoder.decode(VersionHeader.self, from: data).v == IPCVersion.current else { return nil }
        return try decoder.decode(type, from: data)
    }

    /// Replaces the file in one step, so a reader sees the old record or the new one and never a mix.
    func write(_ record: some IPCRecord, to url: URL) throws {
        try makeParent(of: url)
        try JSONEncoder().encode(record).write(to: url, options: .atomic)
    }

    /// Writes the file only if it does not exist. Returns false if it does.
    ///
    /// The record is complete before it gets its final name, so a crash cannot leave a half-written file.
    /// `RENAME_EXCL` makes the check and the rename one step, even between two processes.
    func create(_ record: some IPCRecord, at url: URL) throws -> Bool {
        try makeParent(of: url)
        let temporary = url.deletingLastPathComponent().appending(path: ".\(UUID().uuidString).tmp")
        try JSONEncoder().encode(record).write(to: temporary)
        guard renamex_np(temporary.path, url.path, UInt32(RENAME_EXCL)) != 0 else { return true }
        let code = errno
        try? FileManager.default.removeItem(at: temporary)
        guard code == EEXIST else { throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO) }
        return false
    }

    /// Deleting a file that is already gone is not an error.
    func delete(_ url: URL) throws {
        do {
            try FileManager.default.removeItem(at: url)
        } catch CocoaError.fileNoSuchFile {
            return
        }
    }

    /// The request IDs that have a file in `directory`.
    func requestIds(in directory: URL) throws -> [UUID] {
        do {
            return try FileManager.default.contentsOfDirectory(atPath: directory.path)
                .filter { $0.hasSuffix(".json") }
                .compactMap { UUID(uuidString: String($0.dropLast(".json".count))) }
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
    }

    private func makeParent(of url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    private struct VersionHeader: Decodable {
        let v: Int
    }
}

/// The folder inside the App Group that holds the IPC files.
public enum IPCLocation {
    /// Returns nil when this build cannot reach the App Group, as in an unsigned Simulator build.
    public static func directory(appGroupID: String) -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)?
            .appending(path: "ipc", directoryHint: .isDirectory)
    }
}
