import Foundation

// Where the words that were learned rest. Section 5.8 of ARCHITECTURE_AND_PLAN.md is the contract.
//
//     <App Group>/memory/<generation>/typed.txt     keyboard
//     <App Group>/memory/<generation>/spoken.txt    whoever writes the dictations: the keyboard, or the app if
//                                                   EzraFeatureFlags.dictatesInKeyboard is false
//     <App Group>/memory/<generation>/yours.json    app
//
// This package never looks into a file. What is in them is decided in EzraFormatting, by `Memory`.

/// The folder inside the App Group that holds what was learned.
public enum MemoryLocation {
    /// Returns nil when this build cannot reach the App Group, as in an unsigned Simulator build.
    public static func directory(appGroupID: String) -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)?
            .appending(path: "memory", directoryHint: .isDirectory)
    }
}

/// The three files of one generation, as they are. Nil for one that nobody has written yet.
public struct MemoryFiles: Equatable, Sendable {
    public var typed: Data?
    public var spoken: Data?
    public var yours: Data?

    public init(typed: Data? = nil, spoken: Data? = nil, yours: Data? = nil) {
        (self.typed, self.spoken, self.yours) = (typed, spoken, yours)
    }
}

public enum MemoryFileError: Error, Equatable, Sendable {
    /// Nobody writes a file of this size, so it is not one of ours. It would cost the keyboard its memory.
    case tooLarge
}

/// The folder of the memory, for both sides. Internal on purpose: a process uses `KeyboardMemoryStore` or `MemoryHost`,
/// which offer only the writes that it is allowed to make.
struct MemoryFolder: Sendable {
    enum File: String, CaseIterable {
        case typed = "typed.txt"
        case spoken = "spoken.txt"
        case yours = "yours.json"
    }

    /// A save takes a moment. A file that is still unfinished after this time belongs to a process that has died.
    static let writingLimit = ClipboardName.writingLimit

    /// Four times as much as a writer writes at most.
    static let longestFile = 2_000_000

    let directory: URL
    let disk: ProtectedDisk

    func folder(_ generation: Stamp) -> URL { directory.appending(path: generation.name) }

    func exists(_ generation: Stamp) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: folder(generation).path, isDirectory: &isFolder)
            && isFolder.boolValue
    }

    /// Nil if the generation has no folder: it is retired, or the app has not made it yet.
    ///
    /// Throws if a file is there and cannot be read, as before the first unlock. Nothing may be written over it then.
    func read(_ generation: Stamp) throws -> MemoryFiles? {
        guard exists(generation) else { return nil }
        return MemoryFiles(
            typed: try read(.typed, in: generation), spoken: try read(.spoken, in: generation),
            yours: try read(.yours, in: generation))
    }

    private func read(_ file: File, in generation: Stamp) throws -> Data? {
        let url = folder(generation).appending(path: file.rawValue)
        do {
            let size = try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int
            guard size ?? 0 <= Self.longestFile else { throw MemoryFileError.tooLarge }
            return try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
            return nil
        }
    }

    /// Replaces the file in one step. Fails if the generation has no folder, so nothing that was erased comes back.
    ///
    /// - Parameter mayReplace: gets the file as it is right before that step. If the answer is no, nothing changes.
    /// - Returns: that answer.
    @discardableResult
    func save(
        _ data: Data, as file: File, in generation: Stamp, mayReplace: (Data?) -> Bool = { _ in true }
    ) throws -> Bool {
        let folder = folder(generation)
        // Only this writer uses such names. If a second keyboard is writing in this moment, its rename fails, and it
        // tries again with its next save.
        for name in try disk.names(in: folder) where Self.isUnfinished(name, of: file) {
            try? disk.delete(folder.appending(path: name))
        }
        let unfinished = folder.appending(path: ".\(file.rawValue).\(UUID().uuidString).tmp")
        do {
            try disk.write(data, to: unfinished)
            guard mayReplace(try read(file, in: generation)) else {
                try disk.delete(unfinished)
                return false
            }
            try disk.move(unfinished, to: folder.appending(path: file.rawValue))
            return true
        } catch {
            // A full disk can take a part of it.
            try? disk.delete(unfinished)
            throw error
        }
    }

    /// Deletes what dead processes have left of their saves, because words that the user wants forgotten can be in it.
    ///
    /// iOS can pause a keyboard for longer than the limit. If that one goes on, its rename fails, and its words wait in its
    /// memory for the next save.
    func deleteUnfinished(_ files: [File], in generation: Stamp, now: Date) {
        let folder = folder(generation)
        for name in (try? disk.names(in: folder)) ?? []
        where files.contains(where: { Self.isUnfinished(name, of: $0) }) {
            let url = folder.appending(path: name)
            let written = try? url.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate
            guard let written else { continue }
            // One from the future was written before the clock was put back, and would wait until that day.
            let isFromTheFuture = written > now + ClipboardName.clockTolerance
            if isFromTheFuture || written + Self.writingLimit < now { try? disk.delete(url) }
        }
    }

    private static func isUnfinished(_ name: String, of file: File) -> Bool {
        name.hasPrefix(".\(file.rawValue).") && name.hasSuffix(".tmp")
    }
}

/// The keyboard's side of what was learned. The keyboard is the only writer of `typed.txt`, and of `spoken.txt` if it
/// writes the dictations.
public struct KeyboardMemoryStore: Sendable {
    /// Whether `spoken.txt` belongs to the keyboard. `MemoryHost` leaves it alone then.
    public let ownsSpoken: Bool
    private let folder: MemoryFolder

    public init(directory: URL, ownsSpoken: Bool = EzraFeatureFlags.dictatesInKeyboard) {
        self.init(directory: directory, ownsSpoken: ownsSpoken, disk: ProtectedDisk())
    }

    init(directory: URL, ownsSpoken: Bool = false, disk: ProtectedDisk) {
        self.ownsSpoken = ownsSpoken
        folder = MemoryFolder(directory: directory, disk: disk)
    }

    /// Nil if the generation has no folder. The keyboard then uses nothing and learns nothing. Works without Full Access.
    public func read(_ generation: Stamp) throws -> MemoryFiles? { try folder.read(generation) }

    /// Deletes what a keyboard has left that iOS ended in the middle of a save. Never what another one is writing now.
    public func deleteUnfinished(in generation: Stamp, now: Date) {
        folder.deleteUnfinished(ownsSpoken ? [.typed, .spoken] : [.typed], in: generation, now: now)
    }

    /// Fails if the app has erased the generation in the meantime, and without Full Access.
    ///
    /// iOS can pause a keyboard in the middle of a save, for hours, and another one learns meanwhile. So the file has to be
    /// the one that was read. There is no lock, because iOS ends a process that is paused while it holds one.
    ///
    /// - Parameter old: the file that the new one was made from. Nil if there was none.
    /// - Returns: false if there is another one by now. Nothing has changed then: read it, and start over.
    public func write(typed: Data, replacing old: Data?, in generation: Stamp) throws -> Bool {
        try folder.save(typed, as: .typed, in: generation) { $0 == old }
    }

    /// The same for what was dictated in the keyboard.
    public func write(spoken: Data, replacing old: Data?, in generation: Stamp) throws -> Bool {
        guard ownsSpoken else { return false }
        return try folder.save(spoken, as: .spoken, in: generation) { $0 == old }
    }
}
