import Foundation

/// One copy, as the keyboard shows it.
public struct ClipboardItem: Equatable, Identifiable, Sendable {
    /// Stays the same when the copy is pinned or unpinned. It says nothing about the text.
    public let id: String
    public let text: String
    /// When it was copied, or unpinned. For a pinned copy, when it was pinned.
    public let addedAt: Date
    /// Stays until the user unpins it, and comes before all others.
    public let isPinned: Bool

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
    /// Pinning one more would have to drop another one, which the user has chosen to keep.
    struct TooManyPinned: Error {}

    static let maxRecent = 50
    static let maxPinned = 20

    let directory: URL
    let disk: ClipboardDisk

    private func folder(_ place: ClipboardPlace, in generation: ClipboardStamp) -> URL {
        directory.appending(path: generation.name).appending(path: place.rawValue)
    }

    /// The only function that begins a generation. A second call finishes what a crash has cut off.
    func make(_ generation: ClipboardStamp) throws {
        try disk.makeFolder(directory.appending(path: generation.name))
        try disk.makeFolder(folder(.recent, in: generation))
    }

    /// False before `make`, and after the app has retired the generation.
    func exists(_ generation: ClipboardStamp) -> Bool { isFolder(folder(.recent, in: generation)) }

    private func isFolder(_ url: URL) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) && isFolder.boolValue
    }

    // MARK: Reading

    /// Pinned copies first, then the others, each with the newest first and each text once. No copies if there is no
    /// folder.
    ///
    /// A copy that cannot be read is left out and left alone. It throws only if none can be read.
    ///
    /// This also deletes the second file of a text, and what is more than 50. `save` does the same, but a keyboard can
    /// die in the middle of it. Of a text that is also pinned, the pinned file stays.
    func load(
        _ generation: ClipboardStamp, lifetime: ClipboardOptions.Lifetime, now: Date
    ) throws -> [ClipboardItem] {
        var items: [ClipboardItem] = []
        var texts: Set<Data> = []
        var ids: Set<UUID> = []
        var unreadable = 0
        for place in ClipboardPlace.allCases {
            let folder = folder(place, in: generation)
            // How many pinned copies there are does not matter for the others. No pinned one is ever dropped here.
            var room = place == .recent ? Self.maxRecent : .max
            for name in try names(in: place, of: generation, lifetime: lifetime, now: now) {
                // Another keyboard has unpinned it since it was read above. It is the only file of this copy.
                guard !ids.contains(name.stamp.id) else { continue }
                let file = folder.appending(path: name.fileName)
                guard room > 0 else {
                    try? disk.delete(file)
                    continue
                }
                let data: Data
                do {
                    data = try Data(contentsOf: file)
                } catch CocoaError.fileReadNoSuchFile {
                    // Another process has just erased or moved it.
                    continue
                } catch {
                    unreadable += 1
                    room -= 1
                    continue
                }
                ids.insert(name.stamp.id)
                guard texts.insert(data).inserted else {
                    try? disk.delete(file)
                    continue
                }
                room -= 1
                guard let text = String(data: data, encoding: .utf8), !text.isEmpty else {
                    unreadable += 1
                    continue
                }
                items.append(
                    ClipboardItem(
                        id: name.stamp.id.uuidString, text: text, addedAt: name.stamp.time,
                        isPinned: place == .pinned))
            }
        }
        if items.isEmpty, unreadable > 0 { throw Unreadable() }
        return items
    }

    /// The texts that are not over their time, the newest first.
    private func names(
        in place: ClipboardPlace, of generation: ClipboardStamp, lifetime: ClipboardOptions.Lifetime,
        now: Date
    ) throws -> [ClipboardName] {
        try disk.names(in: folder(place, in: generation))
            .filter {
                place == .pinned || ClipboardName.dueDate(ofFile: $0, lifetime: lifetime, now: now) != nil
            }
            .compactMap { ClipboardName(fileName: $0) }
            .filter { $0.kind == ClipboardName.text }
            .sorted(by: >)
    }

    // MARK: Adding

    /// Returns false if the text is pinned. Then it is there already, and is not added a second time.
    ///
    /// Fails if the generation has no folder, because then it was retired. It never makes one.
    @discardableResult
    func save(
        _ text: String, as name: ClipboardName, in generation: ClipboardStamp,
        lifetime: ClipboardOptions.Lifetime, now: Date
    ) throws -> Bool {
        let folder = folder(.recent, in: generation)
        let unfinished = folder.appending(path: name.unfinishedFileName)
        do {
            try disk.write(Data(text.utf8), to: unfinished)
            try disk.move(unfinished, to: folder.appending(path: name.fileName))
        } catch {
            // A full disk can leave a part of the text. It must not wait for the next sweep.
            try? disk.delete(unfinished)
            throw error
        }
        // Another keyboard may be pinning the same text just now. So the file is written first, and whatever is
        // twice is found afterwards.
        guard let items = try? load(generation, lifetime: lifetime, now: now) else { return true }
        return items.contains { $0.id == name.stamp.id.uuidString }
    }

    // MARK: Pinning

    /// Moves a copy to the pinned ones or back, in front of the others there. Back means that its time starts again.
    /// Does nothing if it is there already.
    ///
    /// This is one rename. So there is no moment in which it is in both places or in none. Throws if the copy is gone,
    /// for example because its time was over.
    func move(_ id: UUID, to place: ClipboardPlace, in generation: ClipboardStamp, now: Date) throws {
        guard let found = try find(id, in: generation) else { throw CocoaError(.fileNoSuchFile) }
        guard found.place != place else { return }
        let folder = folder(place, in: generation)
        if place == .pinned {
            let pinned = try disk.names(in: folder).compactMap { ClipboardName(fileName: $0) }
            guard pinned.count < Self.maxPinned else { throw TooManyPinned() }
            // Not with its parents: if the app has just retired this generation, that would make it again.
            if !isFolder(folder) { try disk.makeFolder(folder, withParents: false) }
        }
        try disk.move(found.file, to: folder.appending(path: found.name.moved(at: now).fileName))
    }

    private func find(
        _ id: UUID, in generation: ClipboardStamp, places: [ClipboardPlace] = ClipboardPlace.allCases
    ) throws -> (name: ClipboardName, place: ClipboardPlace, file: URL)? {
        for place in places {
            let folder = folder(place, in: generation)
            let names = try disk.names(in: folder).compactMap { ClipboardName(fileName: $0) }
            guard let name = names.first(where: { $0.stamp.id == id }) else { continue }
            return (name, place, folder.appending(path: name.fileName))
        }
        return nil
    }

    // MARK: Erasing

    /// Deletes a copy wherever it is.
    func delete(_ id: UUID, in generation: ClipboardStamp) throws {
        if let found = try find(id, in: generation) { try disk.delete(found.file) }
    }

    /// Deletes a copy unless it is pinned. Once the user has pinned it, it is his. Not by its whole name, because
    /// unpinning changes the time in it.
    func deleteRecent(_ id: UUID, in generation: ClipboardStamp) throws {
        if let found = try find(id, in: generation, places: [.recent]) { try disk.delete(found.file) }
    }

    /// Deletes everything but the pinned copies, also files that are still being written, and kinds that this build does
    /// not know. The folder stays.
    ///
    /// Throws if something is left. The rest is deleted all the same.
    func deleteAllRecent(in generation: ClipboardStamp) throws {
        let folder = folder(.recent, in: generation)
        var failure: (any Error)?
        for file in try disk.names(in: folder) {
            do { try disk.delete(folder.appending(path: file)) } catch { failure = failure ?? error }
        }
        if let failure { throw failure }
    }
}
