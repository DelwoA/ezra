import Foundation

/// Every change that the clipboard history and the memory make to the disk, one step at a time.
struct ProtectedDisk: Sendable {
    enum Change: Sendable { case makeFolder, leaveOutOfBackup, write, move, delete }

    /// Called before each change. Tests stop a process here, fill the disk, or let another process act.
    var willChange: @Sendable (Change) throws -> Void = { _ in }

    /// No names if there is no such folder.
    func names(in folder: URL) throws -> [String] {
        do {
            return try FileManager.default.contentsOfDirectory(atPath: folder.path)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
    }

    /// Also finishes a folder that a process has left halfway. A copy in a backup would outlive its time.
    ///
    /// - Parameter withParents: if false, it fails where the folder around it is gone.
    func makeFolder(_ folder: URL, withParents: Bool = true) throws {
        try willChange(.makeFolder)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: withParents)
        } catch CocoaError.fileWriteFileExists where !withParents {
            // Another process was faster.
        }
        try willChange(.leaveOutOfBackup)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = folder
        try folder.setResourceValues(values)
    }

    /// Encrypted with the passcode while the iPhone is locked.
    func write(_ data: Data, to url: URL, options: Data.WritingOptions = []) throws {
        try willChange(.write)
        try data.write(to: url, options: options.union(.completeFileProtection))
    }

    /// One step: whoever looks finds the old name or the new one.
    func move(_ url: URL, to destination: URL) throws {
        try willChange(.move)
        guard rename(url.path, destination.path) != 0 else { return }
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    /// Deleting what is already gone is not an error.
    func delete(_ url: URL) throws {
        try willChange(.delete)
        do {
            try FileManager.default.removeItem(at: url)
        } catch CocoaError.fileNoSuchFile {
            return
        }
    }

    /// Deletes a folder that somebody else could move, save into or show. It first gets a hidden name, which is one step.
    ///
    /// - Parameter place: where it gets that name, and where a sweep deletes it if this process dies.
    func hideAndDelete(_ folder: URL, in place: URL) throws {
        let hidden = place.appending(path: ".\(UUID().uuidString)")
        do {
            try move(folder, to: hidden)
        } catch POSIXError.ENOENT {
            // Another process was faster.
            return
        } catch POSIXError.ENOSPC {
            // The iPhone is full to the last block, and not even a new name fits. Once the first file is gone there is room
            // again, and another keyboard can still pin what is left. The next load deletes such a part.
            return try delete(folder)
        }
        try delete(hidden)
    }
}

extension Sequence {
    /// Carries out the step for each one, also after one has failed. Throws the first failure.
    func attemptEach(_ step: (Element) throws -> Void) throws {
        var failure: (any Error)?
        for element in self {
            do { try step(element) } catch { failure = failure ?? error }
        }
        if let failure { throw failure }
    }
}
