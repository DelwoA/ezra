import Foundation

/// One copy, as the keyboard shows it.
public struct ClipboardItem: Equatable, Identifiable, Sendable {
    public enum Content: Equatable, Sendable {
        case text(String)
        /// Only that it is one. `ClipboardKeeper.smallPicture(of:)` has what the card shows.
        case picture
    }

    /// Stays the same when the copy is pinned or unpinned. It says nothing about what was copied.
    public let id: String
    public let content: Content
    /// When it was copied, or unpinned. For a pinned copy, when it was pinned.
    public let addedAt: Date
    /// Stays until the user unpins it, and comes before all others.
    public let isPinned: Bool

    /// Nil for a picture.
    public var text: String? {
        guard case .text(let text) = content else { return nil }
        return text
    }

    /// Whether it is a text, and all of it one web address.
    public var isLink: Bool { text.map(Self.isLink) ?? false }

    static func isLink(_ text: String) -> Bool {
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
    /// The pinned pictures leave no room for another picture.
    struct NoRoom: Error {}

    static let maxRecent = 50
    static let maxPinned = 20
    /// All pictures together, without the small ones, which are about a hundredth of that.
    static let maxPictureBytes = 100_000_000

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

    /// Pinned copies first, then the others, each with the newest first and each text and picture once. No copies if
    /// there is no folder.
    ///
    /// A copy that cannot be read is left out and left alone. It throws only if none can be read.
    ///
    /// This also deletes the second file of a copy, and what is more than 50 or than the room for pictures. `save` does
    /// the same, but a keyboard can die in the middle of it. Of a copy that is also pinned, the pinned file stays.
    func load(
        _ generation: ClipboardStamp, lifetime: ClipboardOptions.Lifetime, now: Date
    ) throws -> [ClipboardItem] {
        var items: [ClipboardItem] = []
        var texts: Set<Data> = []
        /// The originals, by their number of bytes. Only two with the same number can be equal, so few are ever opened.
        var pictures: [Int: [URL]] = [:]
        var pictureRoom = Self.maxPictureBytes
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
                    try? disk.deleteCopy(file)
                    continue
                }
                let content: ClipboardItem.Content
                switch read(file, kind: name.kind) {
                // Another process has just erased or moved it.
                case .nothing: continue
                case .unreadable:
                    unreadable += 1
                    room -= 1
                    continue
                case .rest:
                    try? disk.deleteCopy(file)
                    continue
                case .text(let text, let data):
                    ids.insert(name.stamp.id)
                    guard texts.insert(data).inserted else {
                        try? disk.deleteCopy(file)
                        continue
                    }
                    content = .text(text)
                case .picture(let original, let bytes):
                    ids.insert(name.stamp.id)
                    let isKnown = pictures[bytes, default: []]
                        .contains {
                            FileManager.default.contentsEqual(atPath: $0.path, andPath: original.path)
                        }
                    // Once one does not fit, neither does an older one, also if it is smaller. Pinned ones always stay.
                    if place == .recent, !isKnown, bytes > pictureRoom { pictureRoom = 0 }
                    guard !isKnown, place == .pinned || bytes <= pictureRoom else {
                        try? disk.deleteCopy(file)
                        continue
                    }
                    pictures[bytes, default: []].append(original)
                    pictureRoom -= bytes
                    content = .picture
                }
                room -= 1
                items.append(
                    ClipboardItem(
                        id: name.stamp.id.uuidString, content: content, addedAt: name.stamp.time,
                        isPinned: place == .pinned))
            }
        }
        if items.isEmpty, unreadable > 0 { throw Unreadable() }
        return items
    }

    private enum Found {
        case nothing
        case unreadable
        /// A picture without one of its files. No process leaves that behind, because only complete ones have a name. If
        /// it is there all the same, nobody can ever show it.
        case rest
        case text(String, Data)
        case picture(original: URL, bytes: Int)
    }

    private func read(_ file: URL, kind: String) -> Found {
        do {
            guard kind == ClipboardName.picture else {
                let data = try Data(contentsOf: file)
                guard let text = String(data: data, encoding: .utf8), !text.isEmpty else {
                    return .unreadable
                }
                return .text(text, data)
            }
            let names = try disk.names(in: file)
            guard let name = names.first(where: { $0.hasPrefix(Self.originalPrefix) }),
                names.contains(Self.small)
            else { return isFolder(file) ? .rest : .nothing }
            // From a later build.
            guard format(ofOriginal: name) != nil else { return .unreadable }
            // Only to see whether it opens, which it does not while the iPhone is locked.
            _ = try Data(contentsOf: file.appending(path: Self.small), options: .alwaysMapped)
            let original = file.appending(path: name)
            guard let bytes = try original.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
                return .unreadable
            }
            return .picture(original: original, bytes: bytes)
        } catch CocoaError.fileReadNoSuchFile {
            return .nothing
        } catch {
            return .unreadable
        }
    }

    /// The copies of the kinds that this build knows, if they are not over their time, the newest first.
    private func names(
        in place: ClipboardPlace, of generation: ClipboardStamp, lifetime: ClipboardOptions.Lifetime,
        now: Date
    ) throws -> [ClipboardName] {
        try disk.names(in: folder(place, in: generation))
            .filter {
                place == .pinned || ClipboardName.dueDate(ofFile: $0, lifetime: lifetime, now: now) != nil
            }
            .compactMap { ClipboardName(fileName: $0) }
            .filter { [ClipboardName.text, ClipboardName.picture].contains($0.kind) }
            .sorted(by: >)
    }

    // MARK: Pictures

    // The two files in the folder of a picture. The first one ends with its format.
    private static let originalPrefix = "original."
    private static let small = "small"

    private func format(ofOriginal name: String) -> ClipboardPicture.Format? {
        .init(rawValue: String(name.dropFirst(Self.originalPrefix.count)))
    }

    /// The picture as it was copied. Its bytes stay in the file until somebody needs them. Nil for a text, and if it is
    /// gone or cannot be read.
    func picture(_ id: UUID, in generation: ClipboardStamp) -> ClipboardPicture? {
        guard let folder = pictureFolder(id, in: generation),
            let name = try? disk.names(in: folder).first(where: { $0.hasPrefix(Self.originalPrefix) }),
            let format = format(ofOriginal: name),
            let original = try? Data(contentsOf: folder.appending(path: name), options: .alwaysMapped)
        else { return nil }
        return ClipboardPicture(format: format, original: original)
    }

    /// What a card shows of a picture. Nil as above.
    func smallPicture(_ id: UUID, in generation: ClipboardStamp) -> Data? {
        pictureFolder(id, in: generation).flatMap { try? Data(contentsOf: $0.appending(path: Self.small)) }
    }

    private func pictureFolder(_ id: UUID, in generation: ClipboardStamp) -> URL? {
        guard let found = try? find(id, in: generation), found.name.kind == ClipboardName.picture else {
            return nil
        }
        return found.file
    }

    private func pinnedPictures(in generation: ClipboardStamp) throws -> [(original: URL, bytes: Int)] {
        let folder = folder(.pinned, in: generation)
        return try disk.names(in: folder).compactMap { file in
            guard ClipboardName(fileName: file)?.kind == ClipboardName.picture,
                case .picture(let original, let bytes) = read(
                    folder.appending(path: file), kind: ClipboardName.picture)
            else { return nil }
            return (original, bytes)
        }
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
        try add(name.with(kind: ClipboardName.text), to: generation, lifetime: lifetime, now: now) {
            try disk.write(Data(text.utf8), to: $0)
        }
    }

    /// The same for a picture. Throws `NoRoom` if the pinned ones take it all.
    ///
    /// - Parameter small: what the card shows, as a file with a picture.
    @discardableResult
    func save(
        _ picture: ClipboardPicture, small: Data, as name: ClipboardName, in generation: ClipboardStamp,
        lifetime: ClipboardOptions.Lifetime, now: Date
    ) throws -> Bool {
        let pinned = try pinnedPictures(in: generation)
        // One that is pinned already needs no room. A text is only compared once it is written, but this may not fit.
        let isPinned = pinned.contains {
            $0.bytes == picture.original.count
                && (try? Data(contentsOf: $0.original, options: .alwaysMapped)) == picture.original
        }
        guard !isPinned else { return false }
        guard pinned.reduce(picture.original.count, { $0 + $1.bytes }) <= Self.maxPictureBytes else {
            throw NoRoom()
        }
        return try add(name.with(kind: ClipboardName.picture), to: generation, lifetime: lifetime, now: now) {
            // Not with its parents: a retired generation must not come back.
            try disk.makeFolder($0, withParents: false)
            try disk.write(
                picture.original, to: $0.appending(path: Self.originalPrefix + picture.format.rawValue))
            try disk.write(small, to: $0.appending(path: Self.small))
        }
    }

    /// - Parameter write: puts the copy at the hidden name that it gets. Only a complete one gets its own name.
    private func add(
        _ name: ClipboardName, to generation: ClipboardStamp, lifetime: ClipboardOptions.Lifetime, now: Date,
        write: (URL) throws -> Void
    ) throws -> Bool {
        let folder = folder(.recent, in: generation)
        let unfinished = folder.appending(path: name.unfinishedFileName)
        do {
            try write(unfinished)
            try disk.move(unfinished, to: folder.appending(path: name.fileName))
        } catch {
            // A full disk can leave a part of the copy. It must not wait for the next sweep.
            try? disk.delete(unfinished)
            throw error
        }
        // Another keyboard may be pinning the same copy just now. So the file is written first, and whatever is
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
        if let found = try find(id, in: generation) { try disk.deleteCopy(found.file) }
    }

    /// Deletes a copy unless it is pinned. Once the user has pinned it, it is his. Not by its whole name, because
    /// unpinning changes the time in it.
    func deleteRecent(_ id: UUID, in generation: ClipboardStamp) throws {
        if let found = try find(id, in: generation, places: [.recent]) { try disk.deleteCopy(found.file) }
    }

    /// Deletes everything but the pinned copies, also files that are still being written, and kinds that this build does
    /// not know. The folder stays.
    ///
    /// Throws if something is left. The rest is deleted all the same.
    func deleteAllRecent(in generation: ClipboardStamp) throws {
        let folder = folder(.recent, in: generation)
        var failure: (any Error)?
        for file in try disk.names(in: folder) {
            do { try disk.deleteCopy(folder.appending(path: file)) } catch { failure = failure ?? error }
        }
        if let failure { throw failure }
    }
}
