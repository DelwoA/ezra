import Foundation

/// One copy, as the keyboard shows it.
public struct ClipboardItem: Equatable, Identifiable, Sendable {
    /// The name of its file. It says nothing about the text.
    public let id: String
    public let text: String
    public let addedAt: Date

    /// Whether the whole text is one web address.
    public var isLink: Bool {
        // Most copies are no link, and this is asked for each card.
        guard text.prefix(4).lowercased() == "http", !text.contains(where: \.isWhitespace),
            let parts = URLComponents(string: text), let scheme = parts.scheme?.lowercased()
        else { return false }
        return ["http", "https"].contains(scheme) && parts.host?.isEmpty == false
    }
}

/// The copies of one generation. Only the keyboard has this: it is the one process that writes them, and the only
/// one that reads what was copied.
struct ClipboardStore: Sendable {
    /// There are copies, and none of them can be read, for example because the iPhone is locked.
    struct Unreadable: Error {}

    static let maxRecent = 50

    let directory: URL
    let disk: ClipboardDisk

    private func recent(_ generation: ClipboardStamp) -> URL {
        directory.appending(path: generation.name).appending(path: ClipboardEraser.recent)
    }

    /// The only function that makes a folder for copies. A second call finishes what a crash has cut off.
    func make(_ generation: ClipboardStamp) throws {
        try disk.makeFolder(directory.appending(path: generation.name))
        try disk.makeFolder(recent(generation))
    }

    /// False before `make`, and after the app has retired the generation.
    func exists(_ generation: ClipboardStamp) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: recent(generation).path, isDirectory: &isFolder)
            && isFolder.boolValue
    }

    /// The newest first, and each text once. No copies if there is no folder.
    ///
    /// A copy that cannot be read is left out and left alone. It throws only if none can be read.
    ///
    /// This also deletes the older file of a text that was copied again, and what is more than 50. `save` does the
    /// same, but a keyboard can die in the middle of it.
    func load(_ generation: ClipboardStamp, now: Date) throws -> [ClipboardItem] {
        let folder = recent(generation)
        let names = try disk.names(in: folder)
            .filter { ClipboardName.dueDate(ofFile: $0, now: now) != nil }
            .compactMap { ClipboardName(fileName: $0) }
            .filter { $0.kind == ClipboardName.text }
            .sorted(by: >)
        var items: [ClipboardItem] = []
        var texts: Set<Data> = []
        var unreadable = 0
        for name in names {
            let file = folder.appending(path: name.fileName)
            guard items.count + unreadable < Self.maxRecent else {
                try? disk.delete(file)
                continue
            }
            let data: Data
            do {
                data = try Data(contentsOf: file)
            } catch CocoaError.fileReadNoSuchFile {
                // Another process has just erased it.
                continue
            } catch {
                unreadable += 1
                continue
            }
            guard texts.insert(data).inserted else {
                try? disk.delete(file)
                continue
            }
            guard let text = String(data: data, encoding: .utf8), !text.isEmpty else {
                unreadable += 1
                continue
            }
            items.append(ClipboardItem(id: name.fileName, text: text, addedAt: name.stamp.time))
        }
        if items.isEmpty, unreadable > 0 { throw Unreadable() }
        return items
    }

    /// Fails if the generation has no folder, because then it was retired. It never makes one.
    func save(_ text: String, as name: ClipboardName, in generation: ClipboardStamp, now: Date) throws {
        let folder = recent(generation)
        let unfinished = folder.appending(path: name.unfinishedFileName)
        do {
            try disk.write(Data(text.utf8), to: unfinished)
            try disk.move(unfinished, to: folder.appending(path: name.fileName))
        } catch {
            // A full disk can leave a part of the text. It must not wait for the next sweep.
            try? disk.delete(unfinished)
            throw error
        }
        _ = try? load(generation, now: now)
    }

    func delete(_ name: ClipboardName, in generation: ClipboardStamp) throws {
        try disk.delete(recent(generation).appending(path: name.fileName))
    }

    /// Also deletes files that are still being written, and kinds that this build does not know. The folder stays.
    ///
    /// Throws if something is left. The rest is deleted all the same.
    func deleteAll(in generation: ClipboardStamp) throws {
        let folder = recent(generation)
        var failure: (any Error)?
        for file in try disk.names(in: folder) {
            do { try disk.delete(folder.appending(path: file)) } catch { failure = failure ?? error }
        }
        if let failure { throw failure }
    }
}
