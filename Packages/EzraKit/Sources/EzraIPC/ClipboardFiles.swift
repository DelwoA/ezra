import Foundation

// Where the clipboard history rests, and how it is erased. Section 5 of ARCHITECTURE_AND_PLAN.md is the contract.
//
//     <App Group>/clipboard/<generation>/recent/<time>-<UUID>.txt
//
// Each copy is one file. The keyboard writes it once and never changes it, so no process can overwrite another's
// work. The time is in the name, so whoever erases opens nothing and needs no file dates.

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

/// The name of the file with one copy: `<time>-<UUID>.<kind>`. No other code knows how it is built.
struct ClipboardName: Hashable, Comparable, Sendable {
    /// Plain UTF-8 text. A new format gets a new kind: a build that does not know it does not show it, and still
    /// erases it on time.
    static let text = "txt"
    static let lifetime: TimeInterval = 24 * 60 * 60
    /// A file that is still being written after this time belongs to a keyboard that has died.
    static let writingLimit: TimeInterval = 10 * 60
    /// How far ahead a time may be. iOS sets the clock right by a few seconds now and then.
    static let clockTolerance: TimeInterval = 60

    let stamp: ClipboardStamp
    let kind: String

    init(time: Date, kind: String = Self.text) {
        stamp = ClipboardStamp(time)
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
    static func dueDate(ofFile file: String, now: Date) -> Date? {
        let isUnfinished = file.hasPrefix(".") && file.hasSuffix(".tmp")
        let name = ClipboardName(fileName: isUnfinished ? file.dropFirst().dropLast(4) : file[...])
        guard let time = name?.stamp.time, time <= now + clockTolerance else { return nil }
        let due = time + (isUnfinished ? writingLimit : lifetime)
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

    /// Also finishes a folder that a process has left halfway. A copy in a backup would outlive its 24 hours.
    func makeFolder(_ folder: URL) throws {
        try willChange(.makeFolder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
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
}

/// Erases copies. It can do nothing else, so the app has this and not the store: it reads names, and never what
/// was copied.
public struct ClipboardEraser: Sendable {
    static let recent = "recent"

    private let directory: URL
    private let disk: ClipboardDisk

    public init(directory: URL) {
        self.init(directory: directory, disk: ClipboardDisk())
    }

    init(directory: URL, disk: ClipboardDisk) {
        self.directory = directory
        self.disk = disk
    }

    /// Erases every copy whose time is over, in every generation, and what a process that died has left behind.
    /// Needs no word from the app. Returns when the next copy is due.
    @discardableResult
    public func sweep(now: Date) -> Date? {
        var next: Date?
        for name in (try? disk.names(in: directory)) ?? [] {
            let folder = directory.appending(path: name)
            guard !name.hasPrefix(".") else {
                try? disk.delete(folder)
                continue
            }
            let recent = folder.appending(path: Self.recent)
            for file in (try? disk.names(in: recent)) ?? [] {
                if let due = ClipboardName.dueDate(ofFile: file, now: now) {
                    next = min(next ?? due, due)
                } else {
                    try? disk.delete(recent.appending(path: file))
                }
            }
        }
        return next
    }

    /// For the app, whose own setting is the newest word: erases every generation but the one that is on.
    ///
    /// There is no way to pass "the user has not chosen", because iOS answers like that too when the app starts
    /// before the first unlock, and that must erase nothing.
    ///
    /// Throws if something is left. The rest is erased all the same.
    public func erase(retiredBy options: ClipboardOptions) throws {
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
        var failure: (any Error)?
        for name in try disk.names(in: directory) where isRetired(name) {
            let hidden = directory.appending(path: name.hasPrefix(".") ? name : ".\(UUID().uuidString)")
            do {
                if !name.hasPrefix(".") { try disk.move(directory.appending(path: name), to: hidden) }
                try disk.delete(hidden)
            } catch POSIXError.ENOENT {
                // Another process was faster.
                continue
            } catch {
                failure = failure ?? error
            }
        }
        if let failure { throw failure }
    }
}
