import Foundation
import Synchronization
import Testing

@testable import EzraIPC

/// Copied pictures on the disk. Each one is a folder that has to behave like the file of a text.
@Suite final class ClipboardPictureStoreTests {
    private let directory = FileManager.default.temporaryDirectory
        .appending(path: "clipboard-\(UUID().uuidString)")
    private var now = Date(timeIntervalSinceReferenceDate: 800_000_000.123)
    private let day: TimeInterval = 24 * 60 * 60
    private let generation = ClipboardStamp(Date(timeIntervalSinceReferenceDate: 800_000_000))
    private let store: ClipboardStore
    private var eraser: ClipboardEraser { ClipboardEraser(directory: directory) }
    private var recent: URL { directory.appending(path: generation.name).appending(path: "recent") }
    private var pinned: URL { directory.appending(path: generation.name).appending(path: "pinned") }

    init() throws {
        store = ClipboardStore(directory: directory, disk: ClipboardDisk())
        try store.make(generation)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    @discardableResult
    private func save(
        _ bytes: String, as format: ClipboardPicture.Format = .png, with store: ClipboardStore? = nil
    ) throws -> Bool {
        now += 1
        return try (store ?? self.store).save(
            ClipboardPicture(format: format, original: Data(bytes.utf8)), small: Data("small \(bytes)".utf8),
            as: ClipboardName(time: now), in: generation, lifetime: .day, now: now)
    }

    private func saveText(_ text: String) throws {
        now += 1
        try store.save(text, as: ClipboardName(time: now), in: generation, now: now)
    }

    /// A picture as a process would have left it, with this many bytes that need no room on the disk.
    @discardableResult
    private func put(bytes: Int, in place: ClipboardPlace = .recent) throws -> UUID {
        now += 1
        let name = ClipboardName(time: now, kind: ClipboardName.picture)
        let folder = directory.appending(path: "\(generation.name)/\(place.rawValue)/\(name.fileName)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("small".utf8).write(to: folder.appending(path: "small"))
        let original = folder.appending(path: "original.public.jpeg").path
        #expect(FileManager.default.createFile(atPath: original, contents: nil))
        #expect(truncate(original, off_t(bytes)) == 0)
        return name.stamp.id
    }

    private func items() throws -> [ClipboardItem] { try store.load(generation, now: now) }

    private func id(_ item: ClipboardItem) throws -> UUID { try #require(UUID(uuidString: item.id)) }

    /// The texts, and the bytes of the pictures.
    private func cards() throws -> [String] {
        try items().map { item in
            try item.text
                ?? String(
                    decoding: #require(store.picture(id(item), in: generation)).original, as: UTF8.self)
        }
    }

    private func names(in folder: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    }

    private func moveFirst(to place: ClipboardPlace, at index: Int = 0, with store: ClipboardStore? = nil)
        throws
    {
        now += 1
        let items = try items()
        try #require(items.indices.contains(index))
        try (store ?? self.store).move(id(items[index]), to: place, in: generation, now: now)
    }

    // MARK: Keeping

    /// Catches a picture that is handed to another app as something that it is not.
    @Test func aPictureComesBackAsItWasCopied() throws {
        for format in ClipboardPicture.Format.allCases { try save("a \(format)", as: format) }
        try saveText("one")
        let items = try items()
        #expect(items.map(\.content) == [.text("one")] + Array(repeating: .picture, count: items.count - 1))
        for (item, format) in zip(items.dropFirst(), ClipboardPicture.Format.allCases.reversed()) {
            let picture = try #require(store.picture(id(item), in: generation))
            #expect(picture == ClipboardPicture(format: format, original: Data("a \(format)".utf8)))
            #expect(store.smallPicture(try id(item), in: generation) == Data("small a \(format)".utf8))
        }
        #expect(store.picture(try id(items[0]), in: generation) == nil, "a text is no picture")
        #expect(store.smallPicture(try id(items[0]), in: generation) == nil)
    }

    /// Catches a history full of one photo, and two photos with the same number of bytes that are taken for one.
    @Test func equalPicturesAreOneCard() throws {
        for bytes in ["aaa", "bbb", "aaa"] { try save(bytes) }
        #expect(try cards() == ["aaa", "bbb"])
        #expect(names(in: recent).count == 2)
        try moveFirst(to: .pinned)
        #expect(try !save("aaa"), "it says that there is no new card")
        #expect(try cards() == ["aaa", "bbb"])
        #expect(try items().map(\.isPinned) == [true, false])
        #expect(names(in: recent).count == 1)
    }

    /// Catches pictures that have a limit of their own, so that there are 50 texts and 50 pictures.
    @Test func picturesAndTextsShareTheirRoom() throws {
        for number in 1...30 {
            try save("picture \(number)")
            try saveText("text \(number)")
        }
        #expect(try cards().count == 50)
        #expect(names(in: recent).count == 50)
        #expect(try cards().last == "picture 6")
        #expect(try cards().first == "text 30")
        for _ in 1...20 {
            now += 1
            try store.move(
                id(#require(items().first { !$0.isPinned })), to: .pinned, in: generation, now: now)
        }
        let last = try id(#require(items().first { !$0.isPinned }))
        #expect(throws: ClipboardStore.TooManyPinned.self) {
            try self.store.move(last, to: .pinned, in: generation, now: now)
        }
    }

    /// Catches an iPhone that slowly fills up with photos, and a new one that goes instead of the oldest.
    @Test func moreThan100MBDropTheOldestPictures() throws {
        try saveText("one")
        // Each has another number of bytes, so that they are not taken for one. Together they leave 190 bytes.
        let ids = try (0..<20).map { try put(bytes: ClipboardPicture.maxBytes - $0) }
        #expect(try items().count == 21)
        let small = try put(bytes: 300)
        #expect(try items().count == 21, "one of them made room")
        #expect(try items().last?.text == "one", "a text needs no room for pictures")
        #expect(try items().first?.id == small.uuidString)
        #expect(try !items().contains { $0.id == ids[0].uuidString })
        #expect(names(in: recent).count == 21)
    }

    /// Catches a small old picture that stays although a newer one had to go.
    @Test func noOlderPictureStaysThanOneThatHadToGo() throws {
        try put(bytes: 300)
        try put(bytes: 60_000_000)
        let newest = try put(bytes: 60_000_001)
        #expect(try items().map(\.id) == [newest.uuidString])
    }

    /// Catches a pinned picture that goes to make room, and a new one that goes at once without a word.
    @Test func pinnedPicturesStayAndCount() throws {
        for number in 1...2 { try put(bytes: 50_000_000 - number, in: .pinned) }
        #expect(throws: ClipboardStore.NoRoom.self) { try save("four") }
        #expect(try save("abc"), "there is room for three bytes")
        #expect(try items().map(\.isPinned) == [true, true, false])
        try moveFirst(to: .pinned, at: 2)
        #expect(try !save("abc"), "it is there already, and that is no question of room")
        try saveText("one")
        #expect(try items().count == 4)
        try moveFirst(to: .recent, at: 1)
        #expect(try save("four"))
        #expect(try items().map(\.isPinned) == [true, true, false, false], "the text, and the new picture")
    }

    // MARK: Time and erasing

    /// Catches a picture that outlives the promise, one that goes early, and one that nobody can delete because it is a
    /// folder.
    @Test func aPictureGoesWhenItsTimeIsOver() throws {
        try save("aaa")
        try save("bbb")
        try moveFirst(to: .pinned)
        let added = try #require(items().last).addedAt
        #expect(eraser.sweep(now: added + day - 1) == added + day)
        #expect(names(in: recent).count == 1)
        #expect(eraser.sweep(now: added + day) == nil)
        #expect(names(in: recent).isEmpty)
        now = added + 30 * day
        #expect(try cards() == ["bbb"], "a pinned one has no time")
        try moveFirst(to: .recent)
        // The clock is set back, so nobody knows how old it is.
        eraser.sweep(now: now - 61)
        #expect(names(in: recent).isEmpty)
    }

    @Test func theUserErasesPicturesLikeTexts() throws {
        for bytes in ["aaa", "bbb", "ccc"] { try save(bytes) }
        try moveFirst(to: .pinned)
        try store.delete(id(#require(items().last)), in: generation)
        #expect(try cards() == ["ccc", "bbb"])
        try store.deleteAllRecent(in: generation)
        #expect(try cards() == ["ccc"])
        try store.delete(id(#require(items().first)), in: generation)
        #expect(names(in: pinned).isEmpty)
    }

    /// Nothing in Ezra leaves this behind. Catches a card without a picture that stays for good.
    @Test(arguments: [ClipboardPlace.recent, .pinned], ["small", "original.public.png"])
    func whatIsLeftOfAPictureGoes(place: ClipboardPlace, isGone: String) throws {
        try save("aaa")
        try save("bbb")
        if place == .pinned { try moveFirst(to: .pinned) }
        let folder = place == .pinned ? pinned : recent
        let name = try #require(names(in: folder).max())
        try FileManager.default.removeItem(at: folder.appending(path: name).appending(path: isGone))
        #expect(try cards() == ["aaa"])
        #expect(!names(in: folder).contains(name))
    }

    /// What an earlier build does with the folder, written with the names that it uses. It asks for the kind, shows only
    /// "txt", and erases by the time in the name. Catches a name that it cannot read, which it would delete at once, or
    /// one that it would show.
    @Test func anEarlierBuildLeavesPicturesAloneAndErasesThemOnTime() throws {
        try save("aaa")
        let file = try #require(names(in: recent).first)
        let parts = file.split(separator: ".")
        #expect(parts.count == 2)
        #expect(parts[1] == "image")
        #expect(parts[1] != "txt")
        let time = try #require(Int64(parts[0].prefix { $0 != "-" }))
        #expect(time == ClipboardName(time: now).stamp.milliseconds)
        #expect(UUID(uuidString: String(parts[0].drop { $0 != "-" }.dropFirst())) != nil)
        // The two ways in which it deletes.
        #expect(eraser.sweep(lifetime: .day, now: now + day - 1).isComplete)
        #expect(names(in: recent) == [file])
        #expect(eraser.sweep(lifetime: .day, now: now + day).isComplete)
        #expect(names(in: recent).isEmpty)
    }

    /// A format that a later build adds. Catches a picture that is lost when somebody goes back to this build.
    @Test func aFormatThatThisBuildDoesNotKnowStays() throws {
        try saveText("one")
        try save("aaa")
        let folder = recent.appending(path: try #require(names(in: recent).max()))
        try FileManager.default.moveItem(
            at: folder.appending(path: "original.public.png"),
            to: folder.appending(path: "original.public.later"))
        #expect(try items().map(\.content) == [.text("one")])
        #expect(names(in: folder).count == 2)
    }

    /// Catches a locked iPhone that wipes the pictures, or shows empty cards.
    @Test func whatCannotBeReadIsNotLost() throws {
        try save("aaa")
        try save("bbb")
        let files = try names(in: recent).flatMap { name in
            let folder = recent.appending(path: name)
            return try FileManager.default.contentsOfDirectory(atPath: folder.path)
                .map { folder.appending(path: $0).path }
        }
        func setPermissions(_ permissions: Int) throws {
            for file in files {
                try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: file)
            }
        }
        try setPermissions(0)
        #expect(throws: ClipboardStore.Unreadable.self) { try self.items() }
        try setPermissions(0o600)
        #expect(try cards() == ["bbb", "aaa"])
    }

    // MARK: Crashes, a full disk, and other processes

    /// The keyboard dies before each change that a save makes. Catches a card with half a picture, and a rest that nobody
    /// deletes.
    @Test func aCrashWhileSavingKeepsWhatWasThere() throws {
        try save("aaa")
        try save("bbb")
        var crashes = 0
        while true {
            let disk = TestDisk()
            disk.crash(after: crashes)
            _ = try? save("aaa", with: ClipboardStore(directory: directory, disk: disk.disk))
            guard disk.hasCrashed else { break }
            #expect(Set(try cards()) == ["aaa", "bbb"], "crash \(crashes)")
            now += 600
            eraser.sweep(now: now)
            #expect(names(in: recent).count == 2, "crash \(crashes)")
            crashes += 1
        }
        #expect(crashes == 7, "the folder, its mark, two files, the rename, and two to delete the older one")
        #expect(try cards() == ["aaa", "bbb"])
    }

    /// Catches half a photo that takes the last room of a full iPhone. It is full from the start, or gets full with the
    /// original, so that there is no room for the small one.
    @Test(arguments: [ClipboardDisk.Change.makeFolder, .leaveOutOfBackup, .write])
    func aFullDiskLeavesNothing(change: ClipboardDisk.Change) throws {
        try save("aaa")
        let disk = TestDisk()
        if change == .makeFolder { disk.fill() } else { disk.before(change) { disk.fill() } }
        let full = ClipboardStore(directory: directory, disk: disk.disk)
        #expect(throws: (any Error).self) { try self.save("bbb", with: full) }
        #expect(try cards() == ["aaa"])
        #expect(names(in: recent).count == 1)
        try full.deleteAllRecent(in: generation)
        #expect(names(in: recent).isEmpty, "erasing needs no space")
    }

    /// The app erases everything just before each change that a save makes. Catches a photo that is there after "off".
    @Test(arguments: [ClipboardDisk.Change.makeFolder, .leaveOutOfBackup, .write, .move])
    func theAppErasesWhileTheKeyboardSaves(change: ClipboardDisk.Change) throws {
        let (eraser, off) = (eraser, ClipboardOptions(isOn: false, after: nil, now: now))
        let disk = TestDisk()
        disk.before(change) { try? eraser.erase(retiredBy: off) }
        #expect(throws: (any Error).self) {
            try self.save("aaa", with: ClipboardStore(directory: directory, disk: disk.disk))
        }
        eraser.sweep(now: now)
        #expect(names(in: directory).isEmpty)
    }

    /// Catches a sweep that takes the folder that is just being filled.
    @Test(arguments: [ClipboardDisk.Change.leaveOutOfBackup, .write, .move, .delete])
    func theAppSweepsWhileTheKeyboardSaves(change: ClipboardDisk.Change) throws {
        try save("aaa")
        let (eraser, time) = (eraser, now + 1)
        let disk = TestDisk()
        disk.before(change) { eraser.sweep(now: time) }
        try save("aaa", with: ClipboardStore(directory: directory, disk: disk.disk))
        #expect(try cards() == ["aaa"])
        #expect(names(in: recent).count == 1)
    }

    /// Another keyboard saves the same picture at each moment. Catches two cards, or none.
    @Test(arguments: [ClipboardDisk.Change.makeFolder, .write, .move])
    func twoKeyboardsSaveTheSamePicture(change: ClipboardDisk.Change) throws {
        let (other, generation, time) = (store, generation, now + 1)
        let disk = TestDisk()
        disk.before(change) {
            _ = try? other.save(
                ClipboardPicture(format: .png, original: Data("aaa".utf8)), small: Data("small aaa".utf8),
                as: ClipboardName(time: time), in: generation, lifetime: .day, now: time)
        }
        try save("aaa", with: ClipboardStore(directory: directory, disk: disk.disk))
        #expect(try cards() == ["aaa"])
        #expect(names(in: recent).count == 1)
    }

    /// The keyboard dies before each change that pinning or unpinning makes. Catches a picture that is there twice, not
    /// at all, or without its files.
    @Test(arguments: [ClipboardPlace.pinned, .recent])
    func aCrashWhilePinningLosesNothing(place: ClipboardPlace) throws {
        try save("aaa")
        if place == .recent { try moveFirst(to: .pinned) }
        var crashes = 0
        while true {
            let disk = TestDisk()
            disk.crash(after: crashes)
            try? moveFirst(to: place, with: ClipboardStore(directory: directory, disk: disk.disk))
            #expect(try cards() == ["aaa"], "crash \(crashes)")
            #expect(names(in: recent).count + names(in: pinned).count == 1, "crash \(crashes)")
            guard disk.hasCrashed else { break }
            crashes += 1
        }
        #expect(crashes > 0)
        #expect(try items().map(\.isPinned) == [place == .pinned])
    }

    /// Everything that deletes a copy.
    enum Way: CaseIterable { case one, oneThatIsNotPinned, all, sweep, load }

    private func delete(_ id: UUID, by way: Way, with disk: TestDisk) throws {
        let store = ClipboardStore(directory: directory, disk: disk.disk)
        switch way {
        case .one: try store.delete(id, in: generation)
        case .oneThatIsNotPinned: try store.deleteRecent(id, in: generation)
        case .all: try store.deleteAllRecent(in: generation)
        case .sweep:
            ClipboardEraser(directory: directory, disk: disk.disk).sweep(lifetime: .day, now: now + day)
        case .load:
            // A newer picture takes all the room.
            if names(in: recent).count == 1 { try put(bytes: ClipboardStore.maxPictureBytes) }
            _ = try store.load(generation, now: now)
        }
    }

    /// Another keyboard pins the picture while it is being deleted. Its files go one after the other, so catches a pin
    /// that keeps a part of them and says that it has worked.
    @Test(arguments: Way.allCases, [ClipboardDisk.Change.move, .delete])
    func aPinDuringADeleteKeepsAllOrNothing(way: Way, change: ClipboardDisk.Change) throws {
        try save("aaa")
        let id = try id(#require(items().first))
        let (other, generation, time) = (store, generation, now)
        let hasPinned = Mutex(false)
        let disk = TestDisk()
        disk.before(change) {
            guard (try? other.move(id, to: .pinned, in: generation, now: time)) != nil else { return }
            hasPinned.withLock { $0 = true }
        }
        try delete(id, by: way, with: disk)
        #expect(
            hasPinned.withLock(\.self) == (change == .move), "no file goes while the picture has its name")
        #expect(try items().contains { $0.id == id.uuidString } == (change == .move))
        #expect(names(in: pinned).count == (change == .move ? 1 : 0))
    }

    /// The process dies before each change of a delete. Catches half a picture that nobody deletes, also a pinned one,
    /// which has no time.
    @Test(arguments: Way.allCases.map { (ClipboardPlace.recent, $0) } + [(.pinned, .one)])
    func aCrashWhileDeletingLeavesNoPart(place: ClipboardPlace, way: Way) throws {
        try save("aaa")
        if place == .pinned { try moveFirst(to: .pinned) }
        let id = try id(#require(items().first))
        for crash in 0...1 {
            let disk = TestDisk()
            disk.crash(after: crash)
            try? delete(id, by: way, with: disk)
            #expect(disk.hasCrashed)
            #expect((store.picture(id, in: generation) != nil) == (crash == 0), "all of it, or none")
        }
        eraser.sweep(now: now)
        #expect(names(in: pinned).isEmpty)
        #expect(!names(in: recent).contains { $0.hasPrefix(".") })
    }

    /// Catches an iPhone without any room that can free none, and a photo that outlives its time there.
    @Test(arguments: Way.allCases)
    func aFullDiskStillLosesPictures(way: Way) throws {
        try save("aaa")
        let id = try id(#require(items().first))
        let disk = TestDisk()
        disk.fill()
        try delete(id, by: way, with: disk)
        #expect(store.picture(id, in: generation) == nil)
        #expect(!names(in: recent).contains { $0.contains(id.uuidString) || $0.hasPrefix(".") })
    }

    /// Another keyboard unpins a picture between the two folders of a load. Catches a load that takes it for a second one
    /// and deletes the only one.
    @Test func anUnpinDuringALoadLosesNothing() throws {
        try save("aaa")
        try moveFirst(to: .pinned)
        let id = try id(#require(items().first))
        // Two keyboards had pinned the same picture. The load deletes the older one, and that is the moment.
        let name = try #require(names(in: pinned).first)
        let older = ClipboardName(time: now - 60, kind: ClipboardName.picture).fileName
        try FileManager.default.copyItem(at: pinned.appending(path: name), to: pinned.appending(path: older))
        let (other, generation, time) = (store, generation, now + 1)
        let disk = TestDisk()
        disk.before(.delete) { try? other.move(id, to: .recent, in: generation, now: time) }
        now = time
        let items = try ClipboardStore(directory: directory, disk: disk.disk).load(generation, now: now)
        #expect(items.count == 1)
        #expect(try cards() == ["aaa"])
        #expect(names(in: pinned).isEmpty)
    }
}

/// What iOS leaves in the keyboard's folder for temporary files when the keyboard dies during a read.
@Suite struct ClipboardLeftoversTests {
    private let world = ClipboardWorld()
    private var folder: URL { world.temporaryDirectory }

    /// - Parameter age: in seconds.
    private func leave(_ name: String, age: TimeInterval) throws {
        let left = folder.appending(path: name)
        try FileManager.default.createDirectory(at: left, withIntermediateDirectories: true)
        try Data("a photo".utf8).write(to: left.appending(path: "photo.heic"))
        try FileManager.default.setAttributes(
            [.modificationDate: world.now - age], ofItemAtPath: left.path)
    }

    private var left: Set<String> {
        let names = [folder, folder.appending(path: "TemporaryItems")]
            .flatMap { (try? FileManager.default.contentsOfDirectory(atPath: $0.path)) ?? [] }
        return Set(names).subtracting(["TemporaryItems"])
    }

    /// Catches a photo that stays on the iPhone for as long as iOS likes, one that goes while another keyboard reads it,
    /// and somebody else's file that goes too.
    @Test func aPhotoFromAReadThatWasCutOffGoes() async throws {
        let prefix = ClipboardLeftovers.prefix
        try leave(prefix + "old", age: 600)
        try leave("TemporaryItems/\(prefix)below", age: 601)
        try leave(prefix + "new", age: 60)
        try leave(prefix + "tomorrow", age: -3600)
        try leave("other", age: 9999)
        // The history is off, as after the user has switched it off because of that photo.
        let due = try #require(await world.keyboard.sweep(now: world.now))
        #expect(left == [prefix + "new", "other"])
        #expect(abs(due.timeIntervalSince(world.now) - 540) < 1, "the keyboard wakes up for the next one")
        #expect(await world.keyboard.sweep(now: due) == nil)
        #expect(left == ["other"])
    }

    /// Catches a photo that outlives the button that promises to delete everything.
    @Test func deleteAllTakesItAtOnce() async throws {
        let world = await ClipboardWorld.on()
        let new = world.temporaryDirectory.appending(path: ClipboardLeftovers.prefix + "new")
        try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
        #expect(await world.keyboard.eraseAll())
        #expect(!FileManager.default.fileExists(atPath: new.path))
    }

    /// Catches one photo that cannot be deleted and keeps all the others, and "deleted" while something is left.
    @Test func oneFailureDoesNotKeepTheOthers() throws {
        let prefix = ClipboardLeftovers.prefix
        for name in ["stuck", "one", "TemporaryItems/\(prefix)two"] {
            try leave(name.hasPrefix("T") ? name : prefix + name, age: 0)
        }
        let stuck = folder.appending(path: prefix + "stuck").path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: stuck)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stuck) }
        let leftovers = ClipboardLeftovers(directory: folder, disk: ClipboardDisk())
        #expect(throws: (any Error).self) { try leftovers.deleteAll() }
        #expect(left == [prefix + "stuck"])
    }

    /// The name is Apple's, and no document has it. Catches a new one, with which every photo would stay. An iPhone can
    /// still differ from this Mac.
    @Test func theSystemStillUsesThisName() async throws {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: "public.png", visibility: .all) { give in
            give(Data([1]), nil)
            return nil
        }
        let file = await withCheckedContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: "public.png") { file, _ in
                continuation.resume(returning: file)
            }
        }
        let folder = try #require(file).deletingLastPathComponent()
        #expect(folder.lastPathComponent.hasPrefix(ClipboardLeftovers.prefix))
        let places = ClipboardLeftovers(directory: .temporaryDirectory, disk: ClipboardDisk()).places
        let parent = folder.deletingLastPathComponent().resolvingSymlinksInPath().path
        #expect(places.map { $0.resolvingSymlinksInPath().path }.contains(parent))
    }
}

/// Which pictures are read, and what becomes of them.
@Suite struct ClipboardPictureTests {
    private func worldThatReadsByItself() async -> ClipboardWorld {
        let world = await ClipboardWorld.on()
        world.copy("first")
        await world.look(.opened)
        return world
    }

    // MARK: What counts as a picture

    /// Catches a photo that the app offers in its best format first, and that is kept in a worse one.
    @Test func theOrderOfTheAppCounts() {
        #expect(
            ClipboardPicture.Format.known(in: ["com.apple.uikit.image", "public.heic", "public.jpeg"])
                == [.heic, .jpeg])
        #expect(ClipboardPicture.Format.known(in: ["public.utf8-plain-text", "public.url"]).isEmpty)
    }

    /// Catches an address in the place of the photo that the user copied in a browser, and a photo in the place of the
    /// text that they copied in a table.
    @Test(
        arguments: [
            ("Total 9.70", true), ("a", true), ("\u{FFFC} Gate B12", true), ("", false), (" \n", false),
            ("\u{FFFC}", false), ("\u{FFFC}\n\u{FFFC}", false), ("https" + "://example.org/a.png", false),
            ("see https" + "://example.org/a.png", true),
        ])
    func realTextWins(text: String, isOutweighed: Bool) {
        #expect(ClipboardPicture.isOutweighed(by: text) == isOutweighed)
    }

    /// Catches a photo or a screenshot that is refused, and a picture that ends the keyboard while it is decoded. The type
    /// is that of the file. An app can offer a WebP as a JPEG, and nobody knows what an AVIF needs.
    @Test(
        arguments: [
            ("public.png", 1320, 2868, true), ("public.png", 4000, 1000, true),
            ("public.png", 4001, 1000, false), ("public.heic", 4032, 3024, true),
            ("public.heif", 8064, 6048, true), ("public.jpeg", 8064, 6048, true),
            ("public.jpeg", 12000, 9000, false), ("org.webmproject.webp", 4032, 3024, false),
            ("com.compuserve.gif", 2000, 1000, true), ("com.compuserve.gif", 2001, 1000, false),
            ("public.avif", 4032, 3024, false),
            ("public.avif", 1000, 1000, true), (nil, 4032, 3024, false), ("public.png", .max, .max, false),
            ("public.jpeg", 0, 10, false), ("public.png", 10, -1, false),
        ] as [(String?, Int, Int, Bool)])
    func onlyWhatFitsIntoMemoryIsDecoded(type: String?, width: Int, height: Int, canDecode: Bool) {
        #expect(ClipboardPicture.canDecode(type, width: width, height: height) == canDecode)
    }

    /// Catches a link that is lost because the picture beside it is too large, and a card with nothing but the sign for a
    /// picture.
    @Test func aLinkStaysIfItsPictureCannot() {
        typealias Content = PasteboardReading.Content
        func choose(_ picture: Content?, _ text: String?) -> String {
            switch Content.choose(picture, or: text) {
            case .text(let text): text
            case .picture: "the picture"
            case .tooLargePicture: "too large"
            case .damagedPicture: "damaged"
            case nil: "nothing"
            }
        }
        let link = "https" + "://example.org/a.png"
        let picture = Content.picture(ClipboardPicture(format: .png, original: Data([1])), small: Data([1]))
        #expect(choose(picture, link) == "the picture")
        #expect([.tooLargePicture, .damagedPicture, nil].map { choose($0, link) } == [link, link, link])
        #expect(choose(.tooLargePicture, "\u{FFFC}") == "too large")
        #expect(choose(.damagedPicture, nil) == "damaged")
        #expect(choose(nil, "\u{FFFC}") == "nothing")
    }

    // MARK: Joining the history

    /// Catches a picture that needs a tap although a text does not, and one that joins twice.
    @Test func aPictureJoinsLikeAText() async throws {
        let world = await ClipboardWorld.on()
        world.copyPicture("a photo")
        #expect(await !world.look(.watched), "iOS may ask")
        #expect(await world.keyboard.note == .newCopy)
        #expect(await world.look(.opened))
        #expect(await world.cards() == ["a photo"])
        // That read was quick, so the next one needs nobody.
        world.copyPicture("a second photo")
        #expect(await world.look(.watched))
        #expect(await !world.look(.asked))
        #expect(await world.keyboard.note == nil)
        world.copy("one")
        #expect(await world.look(.appeared))
        #expect(await world.cards() == ["one", "a second photo", "a photo"])

        let state = try String(contentsOf: world.stateFile, encoding: .utf8)
        #expect(state.contains(".txt"))
        #expect(!state.contains("photo"), "it holds nothing that was copied")
        world.emptyClipboard()
        await world.look(.watched)
        #expect(await world.cards() == ["a second photo", "a photo"])
    }

    /// Catches a photo of a card that joins by itself in the field for its number.
    @Test func inAPrivateFieldAPictureIsOnlyOffered() async {
        let world = await worldThatReadsByItself()
        world.copyPicture("a photo")
        world.isFieldPrivate = true
        #expect(await !world.look(.watched))
        world.isFieldPrivate = false
        #expect(await !world.look(.watched))
        #expect(await world.keyboard.note == .lastCopy)
        #expect(await world.look(.asked))
        #expect(await world.cards() == ["a photo", "first"])
    }

    @Test func aMarkedPictureIsNeverRead() async {
        let world = await worldThatReadsByItself()
        world.copyPicture("hidden", types: ["public.png", "org.nspasteboard.TransientType"])
        for occasion in ClipboardClient.Occasion.allCases { #expect(await !world.look(occasion)) }
        #expect(await world.keyboard.note == .secret)
    }

    /// Catches a photo that iOS refuses and that goes without a word, and a question that comes again by itself.
    @Test func aRefusedPictureIsOffered() async {
        let world = await worldThatReadsByItself()
        world.copyPicture("a photo")
        world.isRefused = true
        #expect(await world.look(.watched))
        #expect(await world.keyboard.note == .refused)
        #expect(await !world.look(.opened))
        world.isRefused = false
        #expect(await world.look(.asked))
        #expect(await world.cards() == ["a photo", "first"])
    }

    // MARK: What is not kept

    /// Catches a picture for which the keyboard has no memory, one without a card and without a reason, and an offer that
    /// can never succeed.
    @Test func whatCannotBeKeptIsExplained() async throws {
        let world = await worldThatReadsByItself()
        let most = Data(count: ClipboardPicture.maxBytes)
        let contents: [(PasteboardReading.Content, ClipboardClient.Note?)] = [
            (.picture(ClipboardPicture(format: .jpeg, original: most), small: Data([1])), nil),
            (
                .picture(ClipboardPicture(format: .jpeg, original: most + Data([1])), small: Data([1])),
                .tooLargePicture
            ),
            (.tooLargePicture, .tooLargePicture),
            (.damagedPicture, .damagedPicture),
        ]
        for (content, note) in contents {
            world.copyPicture("a photo")
            let permit = try #require(
                await world.keyboard.begin(
                    world.facts, on: .watched, around: world.surroundings, now: world.now),
                "a picture that is not kept says nothing about iOS")
            let isNew = await world.keyboard.finish(
                PasteboardReading(change: world.change, content: content, seconds: 0.02), permit,
                now: world.now)
            #expect(isNew == (note == nil))
            #expect(await world.keyboard.note == note)
            #expect(await !world.look(.asked), "it will not get smaller")
        }
        #expect(world.files.count == 2, "the first text and the first picture")
    }

    /// Catches a new picture that goes at once because the pinned ones take all the room, and one that cannot be added
    /// although the user has unpinned another one, as the note says.
    @Test func pinnedPicturesThatTakeAllTheRoomAreNamed() async throws {
        let world = await worldThatReadsByItself()
        let folder = try #require(world.published?.generation).name
        for number in 0..<20 {
            let name = ClipboardName(time: world.now + Double(number), kind: ClipboardName.picture).fileName
            let picture = world.directory.appending(path: "\(folder)/pinned/\(name)")
            try FileManager.default.createDirectory(at: picture, withIntermediateDirectories: true)
            try Data("small".utf8).write(to: picture.appending(path: "small"))
            let original = picture.appending(path: "original.public.png").path
            #expect(FileManager.default.createFile(atPath: original, contents: Data("\(number)".utf8)))
            #expect(truncate(original, off_t(ClipboardPicture.maxBytes)) == 0)
        }
        world.copyPicture("a photo")
        #expect(await world.look(.watched))
        #expect(await world.keyboard.note == .noRoom)
        #expect(await !world.look(.watched), "nothing has changed")
        #expect(await world.look(.asked))
        #expect(await world.keyboard.note == .noRoom)
        #expect(await world.items()?.count == 21)
        let pinned = try #require(await world.items()?.first)
        #expect(await world.keyboard.unpin(pinned.id, now: world.now) == .done)
        #expect(await world.look(.asked))
        #expect(await world.keyboard.note == nil)
        #expect(await world.items()?.first { !$0.isPinned }?.content == .picture)
        world.copy("one")
        #expect(await world.look(.watched), "it still knows that iOS does not ask")
    }

    /// The keyboard dies before each change of a read. Catches a photo that ends every keyboard, and one that can never be
    /// kept.
    @Test func aCrashAtEachStepLeavesAnOffer() async {
        var crashes = 0
        while true {
            let world = await ClipboardWorld.on()
            world.copyPicture("a photo")
            world.disk.crash(after: crashes)
            await world.look(.opened)
            guard world.disk.hasCrashed else { break }
            await world.restartKeyboard()
            if world.reads == 0 {
                #expect(await world.look(.opened), "nothing was read, so it is still new")
            } else {
                #expect(await !world.look(.opened), "crash \(crashes)")
                #expect(await world.keyboard.note == .lastCopy)
                #expect(await world.look(.asked))
            }
            #expect(await world.cards() == ["a photo"], "crash \(crashes)")
            crashes += 1
        }
        #expect(crashes == 11, "the note twice, each with three changes, and five for the picture")
    }

    // MARK: Going back to iOS's clipboard

    /// Catches a tapped picture that Ezra collects again as a new copy, by any keyboard and also after a crash or a
    /// restart, and one that comes back after the user has erased it.
    @Test(arguments: [false, true])
    func aTappedPictureIsNotCollectedAgain(isErased: Bool) async throws {
        let world = await worldThatReadsByItself()
        world.copyPicture("a photo")
        await world.look(.watched)
        let card = try #require(await world.items()?.first)
        let reads = world.reads
        _ = world.put(try #require(await world.keyboard.picture(card.id)))
        if isErased { #expect(await world.keyboard.delete(card.id)) }
        let expected = isErased ? ["first"] : ["a photo", "first"]

        // Another keyboard comes first. The one that has put it there may have died in that moment.
        let other = world.makeKeyboard()
        await other.follow(world.published)
        for keyboard in [other, world.keyboard] {
            for occasion in ClipboardClient.Occasion.allCases {
                #expect(await !world.look(occasion, with: keyboard))
            }
            #expect(await keyboard.note == nil)
        }
        await world.restartPhone()
        #expect(await !world.look(.asked))
        #expect(await world.cards() == expected)
        #expect(world.reads == reads)

        // What comes next is new, and iOS still does not ask.
        world.copy("two")
        #expect(await world.look(.watched))
        #expect(await world.cards() == ["two"] + expected)
    }

    /// Catches a card that goes because another app has emptied the clipboard after the user had pasted its picture.
    @Test func anEmptiedClipboardLeavesATappedPicture() async throws {
        let world = await worldThatReadsByItself()
        world.copyPicture("a photo")
        await world.look(.watched)
        let card = try #require(await world.items()?.first)
        _ = world.put(try #require(await world.keyboard.picture(card.id)))
        await world.look(.watched)
        world.emptyClipboard()
        await world.look(.watched)
        #expect(await world.cards() == ["a photo", "first"])
    }
}
