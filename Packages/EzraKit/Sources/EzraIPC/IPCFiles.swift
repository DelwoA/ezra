import Foundation

/// Where the IPC files are, and how they are read and written.
///
/// Internal on purpose: a process uses `HostStore` or `KeyboardStore`, which offer only the writes that
/// process is allowed to make.
struct IPCFiles: Sendable {
    let root: URL

    var intent: URL { root.appending(path: "intent.json") }
    var status: URL { root.appending(path: "status.json") }
    /// The status can hold dictated words. Its unfinished file always has this name, so the next write replaces what
    /// a crash left behind.
    var unfinishedStatus: URL { root.appending(path: ".status.tmp") }
    var keyboardSeen: URL { root.appending(path: "keyboard-seen.json") }
    var meter: URL { root.appending(path: "meter.bin") }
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

    /// The same, through a file with a known name. Only for a file that one process writes, one write after another.
    func write(_ record: some IPCRecord, to url: URL, through unfinished: URL) throws {
        do {
            try makeParent(of: url)
            try JSONEncoder().encode(record).write(to: unfinished)
            guard rename(unfinished.path, url.path) == 0 else { throw Self.lastError() }
        } catch {
            // A full disk can take a part of the text.
            try? FileManager.default.removeItem(at: unfinished)
            throw error
        }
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

    /// Overwrites the level in place. This happens about 10 times a second, so it skips the atomic replace. A
    /// torn read shows one wrong frame.
    func writeMeter(_ level: Float) throws {
        var bits = level.bitPattern.littleEndian
        try withOpenFile(meter, flags: O_WRONLY | O_CREAT) { file in
            guard pwrite(file, &bits, MemoryLayout.size(ofValue: bits), 0) == MemoryLayout.size(ofValue: bits)
            else { throw Self.lastError() }
        }
    }

    /// Returns nil when nothing was ever recorded.
    func readMeter() throws -> MeterReading? {
        do {
            return try withOpenFile(meter, flags: O_RDONLY) { file in
                var bits: UInt32 = 0
                var info = stat()
                guard fstat(file, &info) == 0 else { throw Self.lastError() }
                guard
                    pread(file, &bits, MemoryLayout.size(ofValue: bits), 0)
                        == MemoryLayout.size(ofValue: bits)
                else { return nil }
                let level = Float(bitPattern: UInt32(littleEndian: bits))
                let time = info.st_mtimespec
                return MeterReading(
                    level: level.isFinite ? min(max(level, 0), 1) : 0,
                    writtenAt: Date(
                        timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_nsec) / 1_000_000_000))
            }
        } catch POSIXError.ENOENT {
            return nil
        }
    }

    private func withOpenFile<Value>(_ url: URL, flags: Int32, _ body: (Int32) throws -> Value) throws
        -> Value
    {
        let file = open(url.path, flags, 0o644)
        guard file >= 0 else { throw Self.lastError() }
        defer { close(file) }
        return try body(file)
    }

    private static func lastError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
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

    /// Writing gives a file its final name last, so any other name is a write that never ended.
    func deleteEverythingButRecords(in directory: URL) throws {
        let records = Set(try requestIds(in: directory).map { "\($0.uuidString).json" })
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names where !records.contains(name) { try delete(directory.appending(path: name)) }
    }

    /// Dictated text must not live on in a backup of the phone. For iOS this is guidance and not a promise.
    func excludeFromBackup() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = root
        try folder.setResourceValues(values)
    }

    private func makeParent(of url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    private struct VersionHeader: Decodable {
        let v: Int
    }
}

/// `meter.bin`, written by the host: how loud the microphone is.
public struct MeterReading: Equatable, Sendable {
    /// From 0 to 1.
    public let level: Float
    /// Tells live audio from the last level of a host that stopped.
    public let writtenAt: Date
}

/// The folder inside the App Group with the speech models that the keyboard uses. The app writes it, and the keyboard only
/// reads.
public enum ModelLocation {
    /// Returns nil when this build cannot reach the App Group.
    public static func directory(appGroupID: String) -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)?
            .appending(path: "models", directoryHint: .isDirectory)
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
