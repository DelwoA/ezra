import Foundation

// Where the clipboard history rests, and how it is erased. Section 5 of ARCHITECTURE_AND_PLAN.md is the contract.
//
//     <App Group>/clipboard/<generation>/recent/<time>-<UUID>.txt
//     <App Group>/clipboard/<generation>/pinned/<time>-<UUID>.txt
//     <App Group>/clipboard/<generation>/recent/<time>-<UUID>.image/   original.<format>, small
//
// Each copy is one file, or for a picture one folder, which is dealt with like a file. The keyboard writes it once and
// never changes it, so no process can overwrite another's work. The time is in the name, so whoever erases opens nothing
// and needs no file dates. Pinning a copy moves its file, and the file gets the time of that moment.

/// The folder inside the App Group that holds the clipboard history.
public enum ClipboardLocation {
    /// Returns nil when this build cannot reach the App Group, as in an unsigned Simulator build.
    public static func directory(appGroupID: String) -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)?
            .appending(path: "clipboard", directoryHint: .isDirectory)
    }
}

/// A moment and a UUID. It names a generation of the history, and every copy.
///
/// Stamps have an order, and that is a safeguard: a process with old news may touch only what is older than its
/// news, and never what another process has just made.
public struct ClipboardStamp: Codable, Hashable, Comparable, Sendable {
    /// Since 1970.
    let milliseconds: Int64
    let id: UUID

    init(_ time: Date, id: UUID = UUID()) {
        // Rounded down, so that nothing lives longer than promised.
        milliseconds = Int64((time.timeIntervalSince1970 * 1000).rounded(.down))
        self.id = id
    }

    /// Later than `previous`, also when the clock was set back in between.
    init(after previous: ClipboardStamp?, now: Date) {
        let stamp = ClipboardStamp(now)
        milliseconds = max(stamp.milliseconds, previous.map { $0.milliseconds + 1 } ?? .min)
        id = stamp.id
    }

    /// Nil for a name that this type did not write.
    init?(name: some StringProtocol) {
        guard let dash = name.firstIndex(of: "-"), let milliseconds = Int64(name[..<dash]),
            let id = UUID(uuidString: String(name[name.index(after: dash)...]))
        else { return nil }
        self.milliseconds = milliseconds
        self.id = id
        guard self.name == name else { return nil }
    }

    var name: String { "\(milliseconds)-\(id.uuidString)" }
    var time: Date { Date(timeIntervalSince1970: Double(milliseconds) / 1000) }

    public static func < (left: ClipboardStamp, right: ClipboardStamp) -> Bool {
        (left.milliseconds, left.id) < (right.milliseconds, right.id)
    }
}

/// The two folders of a generation.
enum ClipboardPlace: String, CaseIterable {
    /// Without a lifetime. In front, where the keyboard shows both.
    case pinned
    case recent
}

/// The name of the file or the folder with one copy: `<time>-<UUID>.<kind>`. No other code knows how it is built.
struct ClipboardName: Hashable, Comparable, Sendable {
    /// Plain UTF-8 text. A new format gets a new kind: a build that does not know it does not show it, and still
    /// erases it on time.
    static let text = "txt"
    /// A folder with the picture as it was copied, and a small one for the card.
    static let picture = "image"
    /// A file that is still being written after this time belongs to a keyboard that has died.
    static let writingLimit: TimeInterval = 10 * 60
    /// How far ahead a time may be. iOS sets the clock right by a few seconds now and then.
    static let clockTolerance: TimeInterval = 60

    /// When the copy was added, or when it was pinned or unpinned.
    let stamp: ClipboardStamp
    let kind: String

    init(time: Date, kind: String = Self.text) {
        stamp = ClipboardStamp(time)
        self.kind = kind
    }

    /// For a file that moves. It is the same copy, so its UUID stays.
    func moved(at now: Date) -> ClipboardName { ClipboardName(stamp: .init(now, id: stamp.id), kind: kind) }

    /// The same copy, once it is known what it is.
    func with(kind: String) -> ClipboardName { ClipboardName(stamp: stamp, kind: kind) }

    private init(stamp: ClipboardStamp, kind: String) {
        self.stamp = stamp
        self.kind = kind
    }

    init?(fileName: some StringProtocol) {
        guard let dot = fileName.firstIndex(of: "."), let stamp = ClipboardStamp(name: fileName[..<dot])
        else { return nil }
        self.stamp = stamp
        kind = String(fileName[fileName.index(after: dot)...])
    }

    var fileName: String { "\(stamp.name).\(kind)" }
    /// The file has this name until it is complete.
    var unfinishedFileName: String { ".\(fileName).tmp" }

    static func < (left: ClipboardName, right: ClipboardName) -> Bool {
        (left.stamp, left.kind) < (right.stamp, right.kind)
    }

    /// When a file in `recent/` has to go. Nil if that is now: its time is over, it is dated in the future, so
    /// that nobody knows how old it is, or its name holds no time.
    static func dueDate(ofFile file: String, lifetime: ClipboardOptions.Lifetime, now: Date) -> Date? {
        let isUnfinished = file.hasPrefix(".") && file.hasSuffix(".tmp")
        let name = ClipboardName(fileName: isUnfinished ? file.dropFirst().dropLast(4) : file[...])
        guard let time = name?.stamp.time, time <= now + clockTolerance else { return nil }
        let due = time + (isUnfinished ? writingLimit : lifetime.seconds)
        return due > now ? due : nil
    }
}

/// Every change that the clipboard history makes to the disk, one step at a time.
struct ClipboardDisk: Sendable {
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

    /// Deletes a copy, in such a way that nobody can keep a part of it.
    ///
    /// A picture is a folder, whose files go one after the other, and another keyboard could pin it in between. So it
    /// first gets a hidden name in `recent/`, which is one step. If this process dies after that, the next sweep finds it
    /// there.
    func deleteCopy(_ url: URL) throws {
        guard ClipboardName(fileName: url.lastPathComponent)?.kind == ClipboardName.picture else {
            return try delete(url)
        }
        let generation = url.deletingLastPathComponent().deletingLastPathComponent()
        try hideAndDelete(url, in: generation.appending(path: ClipboardPlace.recent.rawValue))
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

/// What iOS leaves behind if the keyboard dies while it reads a copied picture: all of the picture, in the folder for
/// temporary files. iOS deletes it only after the read, and empties that folder when it likes. Only the keyboard can
/// open the folder.
struct ClipboardLeftovers: Sendable {
    /// How iOS names the folder of such a read. The rest of the name is random.
    static let prefix = ".com.apple.Foundation.NSItemProvider."

    /// The keyboard's folder for temporary files.
    let directory: URL
    let disk: ClipboardDisk

    /// Where iOS makes that folder: at the top, or as macOS does, one below.
    var places: [URL] { [directory, directory.appending(path: "TemporaryItems")] }

    /// Deletes each one that no other keyboard can still be reading. Returns when the next one is due.
    @discardableResult
    func sweep(now: Date) -> Date? {
        var next: Date?
        for folder in places.flatMap({ (try? folders(in: $0)) ?? [] }) {
            let made = try? folder.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate
            if let made, made <= now + ClipboardName.clockTolerance, made + ClipboardName.writingLimit > now {
                next = min(next ?? .distantFuture, made + ClipboardName.writingLimit)
            } else {
                try? disk.delete(folder)
            }
        }
        return next
    }

    /// Also those that another keyboard is reading. Its read then fails.
    ///
    /// Throws if something is left. The rest is deleted all the same.
    func deleteAll() throws {
        try places.attemptEach { try folders(in: $0).attemptEach(disk.delete) }
    }

    private func folders(in place: URL) throws -> [URL] {
        try disk.names(in: place).filter { $0.hasPrefix(Self.prefix) }.map { place.appending(path: $0) }
    }
}

/// Erases copies. It can do nothing else: it reads names, and never what was copied. The app reaches it only through
/// `ClipboardHost`, which keeps the steps in order.
struct ClipboardEraser: Sendable {
    private let directory: URL
    private let disk: ClipboardDisk

    init(directory: URL, disk: ClipboardDisk = ClipboardDisk()) {
        self.directory = directory
        self.disk = disk
    }

    /// Erases every copy whose time is over, in every generation, and what a process that died has left behind. It
    /// never looks at pinned copies.
    ///
    /// - Parameter lifetime: what the user has chosen. `longest` for a process that does not know.
    /// - Returns: when the next copy is due, and whether nothing is left that should have gone.
    @discardableResult
    func sweep(lifetime: ClipboardOptions.Lifetime, now: Date) -> (next: Date?, isComplete: Bool) {
        var next: Date?
        var isComplete = true
        /// One failure does not stop the rest.
        func attempt<Result>(_ step: () throws -> Result) -> Result? {
            do { return try step() } catch {
                isComplete = false
                return nil
            }
        }
        for name in attempt({ try disk.names(in: directory) }) ?? [] {
            let folder = directory.appending(path: name)
            guard !name.hasPrefix(".") else {
                attempt { try disk.delete(folder) }
                continue
            }
            let recent = folder.appending(path: ClipboardPlace.recent.rawValue)
            for file in attempt({ try disk.names(in: recent) }) ?? [] {
                if let due = ClipboardName.dueDate(ofFile: file, lifetime: lifetime, now: now) {
                    next = min(next ?? due, due)
                } else {
                    attempt { try disk.deleteCopy(recent.appending(path: file)) }
                }
            }
        }
        return (next, isComplete)
    }

    /// For the app, whose own setting is the newest word: erases every generation but the one that is on, pinned copies
    /// too.
    ///
    /// There is no way to pass "the user has not chosen", because iOS answers like that too when the app starts
    /// before the first unlock, and that must erase nothing.
    ///
    /// Throws if something is left. The rest is erased all the same.
    func erase(retiredBy options: ClipboardOptions) throws {
        let current = options.isOn ? options.generation.name : nil
        try retire { $0 != current }
    }

    /// For the keyboard, which may have read the setting a while ago: iOS can pause it at any point. So it spares
    /// a generation that is newer than the one it knows, and a name that it does not understand.
    func erase(before generation: ClipboardStamp) throws {
        try retire { name in ClipboardStamp(name: name).map { $0 < generation } ?? false }
    }

    /// A folder first gets a hidden name, which is one step. From then on nobody can save into it or show it, and
    /// if this process dies, the next sweep deletes it.
    private func retire(where isRetired: (String) -> Bool) throws {
        try disk.names(in: directory).filter(isRetired).attemptEach { name in
            let folder = directory.appending(path: name)
            if name.hasPrefix(".") {
                try disk.delete(folder)
            } else {
                try disk.hideAndDelete(folder, in: directory)
            }
        }
    }
}
