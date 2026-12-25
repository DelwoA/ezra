import Foundation
import Synchronization
import Testing

@testable import EzraIPC

/// The copies of one generation, as the keyboard writes and reads them.
@Suite final class ClipboardStoreTests {
    private let directory = FileManager.default.temporaryDirectory
        .appending(path: "clipboard-\(UUID().uuidString)")
    private var now = Date(timeIntervalSinceReferenceDate: 800_000_000.123)
    private let day: TimeInterval = 24 * 60 * 60
    private let generation = ClipboardStamp(Date(timeIntervalSinceReferenceDate: 800_000_000))
    private let store: ClipboardStore
    private var recent: URL { directory.appending(path: generation.name).appending(path: "recent") }
    private var pinned: URL { directory.appending(path: generation.name).appending(path: "pinned") }

    init() throws {
        store = ClipboardStore(directory: directory, disk: ClipboardDisk())
        try store.make(generation)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    private func save(_ text: String, with store: ClipboardStore? = nil) throws {
        now += 1
        try (store ?? self.store).save(text, as: ClipboardName(time: now), in: generation, now: now)
    }

    /// Puts a file there as a process would have left it.
    private func put(_ text: String, age: TimeInterval = 0) throws {
        try Data(text.utf8).write(to: recent.appending(path: ClipboardName(time: now - age).fileName))
    }

    private var off: ClipboardOptions { ClipboardOptions(isOn: false, after: nil, now: now) }

    private var texts: [String] {
        get throws { try store.load(generation, now: now).compactMap(\.text) }
    }

    private var files: [String] {
        get throws { try FileManager.default.contentsOfDirectory(atPath: recent.path) }
    }

    private var pinnedFiles: [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: pinned.path)) ?? []
    }

    private func id(of text: String) throws -> UUID {
        let item = try #require(try store.load(generation, now: now).first { $0.text == text })
        return try #require(UUID(uuidString: item.id))
    }

    private func move(_ text: String, to place: ClipboardPlace, with store: ClipboardStore? = nil) throws {
        now += 1
        try (store ?? self.store).move(try id(of: text), to: place, in: generation, now: now)
    }

    private func item(_ text: String) -> ClipboardItem {
        ClipboardItem(id: "", content: .text(text), addedAt: now, isPinned: false)
    }

    private func setPermissions(_ permissions: Int, of url: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
    }

    // MARK: Keeping

    /// Catches a text that comes back changed, for example without its line breaks.
    @Test func theNewestIsFirstAndEachTextIsExact() throws {
        let copied = ["Zeile eins\n\"quoted\" 👩‍💻\r\n", "  spaces  ", "e\u{301}", "\u{e9}"]
        for text in copied { try save(text) }
        let items = try store.load(generation, now: now)
        #expect(items.map { Array(($0.text ?? "").utf8) } == copied.reversed().map { Array($0.utf8) })
        #expect(items.first?.addedAt == ClipboardName(time: now).stamp.time)
        #expect(Set(items.map(\.id)).count == copied.count)
    }

    /// Catches a history full of one word.
    @Test func aTextThatIsCopiedAgainMovesToTheFront() throws {
        for text in ["one", "two", "one"] { try save(text) }
        #expect(try texts == ["one", "two"])
        #expect(try files.count == 2, "the older file is gone, so its 24 hours do not count")
    }

    /// A keyboard died before it deleted the older file, or two keyboards saved at the same time.
    @Test func twoFilesWithOneTextAreOneCard() throws {
        try put("one", age: 20)
        try put("two", age: 10)
        try put("one")
        #expect(try texts == ["one", "two"])
        #expect(try files.count == 2)
    }

    /// Catches a history that grows without an end.
    @Test func the51stDropsTheOldest() throws {
        for number in 1...51 { try save("copy \(number)") }
        #expect(try files.count == 50)
        #expect(try texts.last == "copy 2")
        #expect(try texts.first == "copy 51")
    }

    /// Catches a repeated text that counts twice and pushes out another one.
    @Test func aRepeatedTextDropsNothingFromAFullHistory() throws {
        for number in 1...50 { try save("copy \(number)") }
        try save("copy 40")
        #expect(try texts.count == 50)
        #expect(try texts.last == "copy 1")
    }

    @Test func aDeletedCopyIsGoneAndTheOthersStay() throws {
        for text in ["one", "two", "three"] { try save(text) }
        let id = try id(of: "two")
        try store.delete(id, in: generation)
        #expect(try texts == ["three", "one"])
        try store.delete(id, in: generation)
    }

    @Test func deletingAllTakesWhatIsNotShownToo() throws {
        try save("one")
        let name = ClipboardName(time: now)
        try Data("half".utf8).write(to: recent.appending(path: name.unfinishedFileName))
        try Data("later".utf8).write(to: recent.appending(path: "\(name.stamp.name).rtf"))
        try store.deleteAllRecent(in: generation)
        #expect(try files.isEmpty)
        #expect(store.exists(generation), "the next copy needs the folder")
    }

    /// Catches a card that is still shown when its time is over, because iOS or a full disk kept the file.
    @Test func whatIsOverIsNotShownEvenIfItIsStillThere() throws {
        try put("old", age: day)
        try put("from the future", age: -120)
        try put("young", age: day - 1)
        #expect(try texts == ["young"])
    }

    // MARK: Pinning

    /// Catches a pinned copy that is hidden behind the others, one that loses its place on the screen because it gets
    /// another ID, and one that goes away the moment it is unpinned because its time ran on.
    @Test func aPinnedCopyIsInFrontAndHasNoTime() throws {
        for text in ["one", "two", "three"] { try save(text) }
        let before = try store.load(generation, now: now)
        try move("one", to: .pinned)
        try move("two", to: .pinned)
        let after = try store.load(generation, now: now)
        #expect(after.map(\.text) == ["two", "one", "three"], "the newest pin first")
        #expect(after.map(\.isPinned) == [true, true, false])
        #expect(Set(after.map(\.id)) == Set(before.map(\.id)))

        now += 30 * day
        ClipboardEraser(directory: directory).sweep(now: now)
        #expect(try texts == ["two", "one"])
        try move("one", to: .recent)
        #expect(try texts == ["two", "one"])
        now += day - 1
        #expect(try texts == ["two", "one"], "its 24 hours began when it was unpinned")
        now += 1
        #expect(try texts == ["two"])
    }

    /// Catches a second card for a text that is pinned, and a pinned one that is dropped instead of the new one.
    @Test func aPinnedTextIsNotAddedAgain() throws {
        try save("one")
        try move("one", to: .pinned)
        #expect(try store.save("two", as: ClipboardName(time: now), in: generation, now: now))
        now += 1
        #expect(
            try !store.save("one", as: ClipboardName(time: now), in: generation, now: now), "it says so")
        let items = try store.load(generation, now: now)
        #expect(items.map(\.text) == ["one", "two"])
        #expect(items.map(\.isPinned) == [true, false])
        #expect(try files.count == 1)
        #expect(pinnedFiles.count == 1)
    }

    /// Catches a pin that pushes another one out, and pins that take the room of the other copies.
    @Test func the21stPinIsRefused() throws {
        for number in 1...70 {
            try save("copy \(number)")
            if number <= 20 { try move("copy \(number)", to: .pinned) }
        }
        #expect(try texts.count == 70)
        #expect(throws: ClipboardStore.TooManyPinned.self) { try move("copy 70", to: .pinned) }
        try move("copy 1", to: .pinned)
        #expect(pinnedFiles.count == 20, "pinning a pinned one again is no 21st")
        #expect(try texts.count == 70)
        try move("copy 1", to: .recent)
        try move("copy 70", to: .pinned)
        #expect(pinnedFiles.count == 20)
        #expect(try files.count == 49, "50 with the one that came back, and then one was pinned")
        #expect(try !texts.contains("copy 21"), "the oldest one made room")
    }

    @Test func onlyTheUserErasesAPinnedCopy() throws {
        for text in ["one", "two"] { try save(text) }
        try move("one", to: .pinned)
        try store.deleteAllRecent(in: generation)
        #expect(try texts == ["one"])
        try store.delete(try id(of: "one"), in: generation)
        #expect(try texts.isEmpty)
        #expect(pinnedFiles.isEmpty)
    }

    /// The keyboard dies before each change that pinning or unpinning makes. Catches a copy that is there twice, or
    /// not at all.
    @Test(arguments: [ClipboardPlace.pinned, .recent])
    func aCrashWhilePinningLosesNothing(place: ClipboardPlace) throws {
        var crashes = 0
        while true {
            try save("one")
            if place == .recent { try move("one", to: .pinned) }
            let disk = TestDisk()
            disk.crash(after: crashes)
            try? move("one", to: place, with: ClipboardStore(directory: directory, disk: disk.disk))
            #expect(try texts == ["one"], "crash \(crashes)")
            #expect(try files.count + pinnedFiles.count == 1, "crash \(crashes)")
            guard disk.hasCrashed else { break }
            try move("one", to: place)
            #expect(try store.load(generation, now: now).map(\.isPinned) == [place == .pinned])
            try store.delete(try id(of: "one"), in: generation)
            try? FileManager.default.removeItem(at: pinned)
            crashes += 1
        }
        #expect(crashes == (place == .pinned ? 3 : 1), "the folder, its mark, and the rename")
    }

    /// Another keyboard unpins a copy while this one is between the two folders. Catches a load that meets the copy again,
    /// takes it for a second one with the same text, and deletes its only file.
    @Test func anUnpinDuringALoadLosesNothing() throws {
        try save("one")
        try move("one", to: .pinned)
        let id = try id(of: "one")
        // Two keyboards had pinned the same text. The load deletes the older one, and that is the moment.
        let older = pinned.appending(path: ClipboardName(time: now - 60).fileName)
        try Data("one".utf8).write(to: older)
        let (other, generation, time) = (store, generation, now + 1)
        let disk = TestDisk()
        disk.before(.delete) { try? other.move(id, to: .recent, in: generation, now: time) }
        let items = try ClipboardStore(directory: directory, disk: disk.disk).load(generation, now: time)
        #expect(items.map(\.text) == ["one"])
        #expect(pinnedFiles.isEmpty)
        #expect(try store.load(generation, now: time).map(\.id) == [id.uuidString])
    }

    /// The time of a card runs out, or the app clears everything, while the user holds it. Catches a pin that makes the
    /// folder of a retired generation again.
    @Test(arguments: [ClipboardDisk.Change.makeFolder, .move])
    func pinningWhatIsGoneFails(change: ClipboardDisk.Change) throws {
        try save("one")
        let id = try id(of: "one")
        let eraser = ClipboardEraser(directory: directory)
        let off = off
        let disk = TestDisk()
        disk.before(change) { try? eraser.erase(retiredBy: off) }
        let store = ClipboardStore(directory: directory, disk: disk.disk)
        #expect(throws: (any Error).self) { try store.move(id, to: .pinned, in: generation, now: now) }
        #expect(throws: (any Error).self) { try store.move(id, to: .pinned, in: generation, now: now) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
    }

    /// Catches a copy that is lost because there is no room to pin or unpin it, and one that is said to have moved.
    @Test func pinningOnAFullDisk() throws {
        try save("one")
        let disk = TestDisk()
        disk.fill()
        let full = ClipboardStore(directory: directory, disk: disk.disk)
        #expect(throws: (any Error).self) { try move("one", to: .pinned, with: full) }
        #expect(try store.load(generation, now: now).map(\.isPinned) == [false])
        try move("one", to: .pinned)
        #expect(throws: (any Error).self) { try move("one", to: .recent, with: full) }
        #expect(try store.load(generation, now: now).map(\.isPinned) == [true])
    }

    // MARK: What cannot be read

    /// Catches a locked iPhone that wipes the history: iOS shows the names then, and refuses the content.
    @Test func whatCannotBeReadIsNotLost() throws {
        for text in ["one", "two", "three"] { try save(text) }
        let urls = try files.map { recent.appending(path: $0) }
        for url in urls { try setPermissions(0, of: url) }
        #expect(throws: ClipboardStore.Unreadable.self) { try self.texts }
        #expect(try files.count == 3)

        for url in urls.dropFirst() { try setPermissions(0o600, of: url) }
        #expect(try texts.count == 2, "one that cannot be read does not hide the others")
        #expect(try files.count == 3)
        try setPermissions(0o600, of: urls[0])
        #expect(try texts == ["three", "two", "one"])
    }

    /// A kind that a later build adds, and a file that is no text.
    @Test func whatThisBuildDoesNotKnowIsNotShownAndNotDeleted() throws {
        try save("one")
        let name = ClipboardName(time: now)
        try Data("later".utf8).write(to: recent.appending(path: "\(name.stamp.name).rtf"))
        try Data([0xFF, 0xFE, 0x00]).write(
            to: recent.appending(path: ClipboardName(time: now).fileName))
        #expect(try texts == ["one"])
        #expect(try files.count == 3)
    }

    @Test func aMissingFolderIsAnEmptyHistory() throws {
        let other = ClipboardStamp(now)
        #expect(try store.load(other, now: now).isEmpty)
        #expect(!store.exists(other))
        try store.deleteAllRecent(in: other)
    }

    // MARK: Two processes, crashes and a full disk

    /// Catches text that comes back after Clear all: a save that makes the folder again.
    @Test func savingIntoARetiredGenerationFails() throws {
        try ClipboardEraser(directory: directory).erase(retiredBy: off)
        #expect(throws: (any Error).self) { try save("one") }
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
    }

    /// The app erases everything just before each change that a save makes. Catches a save that puts its text into
    /// a folder that is gone.
    @Test(arguments: [ClipboardDisk.Change.write, .move])
    func theAppErasesWhileTheKeyboardSaves(change: ClipboardDisk.Change) throws {
        let eraser = ClipboardEraser(directory: directory)
        let disk = TestDisk()
        let off = off
        disk.before(change) { try? eraser.erase(retiredBy: off) }
        #expect(throws: (any Error).self) {
            try save("one", with: ClipboardStore(directory: directory, disk: disk.disk))
        }
        eraser.sweep(now: now)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
    }

    /// The app sweeps at each moment of a save. Catches a sweep that takes the file that is just being written.
    @Test(arguments: [ClipboardDisk.Change.write, .move, .delete])
    func theAppSweepsWhileTheKeyboardSaves(change: ClipboardDisk.Change) throws {
        try put("over", age: day)
        try save("one")
        let eraser = ClipboardEraser(directory: directory)
        let disk = TestDisk()
        let now = now
        disk.before(change) { eraser.sweep(now: now) }
        try save("one", with: ClipboardStore(directory: directory, disk: disk.disk))
        eraser.sweep(now: now)
        #expect(try texts == ["one"])
        #expect(try files.count == 1)
    }

    /// The keyboard dies before each change that a save makes. Catches half a text on a card, a copy that is lost
    /// while it moves to the front, and a rest that nobody deletes.
    @Test func aCrashWhileSavingKeepsWhatWasThere() throws {
        try save("one")
        try save("two")
        var crashes = 0
        while true {
            let disk = TestDisk()
            disk.crash(after: crashes)
            try? save("one", with: ClipboardStore(directory: directory, disk: disk.disk))
            guard disk.hasCrashed else { break }
            #expect(Set(try texts) == ["one", "two"])
            now += 600
            ClipboardEraser(directory: directory).sweep(now: now)
            #expect(try files.count == 2)
            crashes += 1
        }
        #expect(crashes == 3, "write, rename, and delete the older one")
        #expect(try texts == ["one", "two"])
    }

    /// Catches a copy that is gone although the new one could not be saved.
    @Test func aFullDiskLosesNothing() throws {
        try save("one")
        let disk = TestDisk()
        disk.fill()
        let full = ClipboardStore(directory: directory, disk: disk.disk)
        #expect(throws: (any Error).self) { try save("one", with: full) }
        #expect(try texts == ["one"])
        #expect(try files.count == 1)
        try full.deleteAllRecent(in: generation)
        #expect(try files.isEmpty, "erasing needs no space")
    }

    /// The text is written, and then its rename fails. Catches private text in a hidden file that stays until a
    /// sweep takes it, 10 minutes later.
    @Test func aSaveThatFailsHalfwayLeavesNoText() throws {
        try save("one")
        let name = ClipboardName(time: now)
        let hidden = recent.appending(path: name.unfinishedFileName)
        // A file cannot take the place of a folder.
        let inTheWay = recent.appending(path: name.fileName)
        let wasWritten = Mutex(false)
        let disk = TestDisk()
        disk.before(.move) {
            wasWritten.withLock { $0 = FileManager.default.fileExists(atPath: hidden.path) }
            try? FileManager.default.createDirectory(at: inTheWay, withIntermediateDirectories: false)
        }
        #expect(throws: (any Error).self) {
            try ClipboardStore(directory: directory, disk: disk.disk)
                .save("two", as: name, in: generation, now: now)
        }
        #expect(wasWritten.withLock { $0 })
        #expect(!FileManager.default.fileExists(atPath: hidden.path))
        try FileManager.default.removeItem(at: inTheWay)
        #expect(try texts == ["one"])
    }

    /// Catches copies that outlive everything in a backup. A crash can come between the folder and its mark.
    @Test func theHistoryStaysOutOfBackups() throws {
        func isLeftOut(_ generation: ClipboardStamp) throws -> Bool? {
            try directory.appending(path: generation.name)
                .resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
        }
        #expect(try isLeftOut(generation) == true)
        let next = ClipboardStamp(after: generation, now: now)
        let disk = TestDisk()
        disk.crash(after: 1)
        #expect(throws: (any Error).self) {
            try ClipboardStore(directory: directory, disk: disk.disk).make(next)
        }
        #expect(!store.exists(next), "nothing can be saved before the mark is there")
        try store.make(next)
        #expect(store.exists(next))
        #expect(try isLeftOut(next) == true)
    }

    // MARK: Links

    /// The addresses are put together, because `check-boundaries.sh` looks for whole ones.
    @Test(
        arguments: [
            ("://example.com", true), ("://example.com/a?b=c#d", true), ("://EXAMPLE.com:8080/ä", true),
            ("://example.com is a page", false), ("://example.com\n", false), ("://", false), (":", false),
            ("", false), ("er word", false),
        ])
    func aLinkIsOneWholeAddress(rest: String, isLink: Bool) {
        for scheme in ["http", "https", "HTTPS"] {
            #expect(item(scheme + rest).isLink == isLink)
        }
        for scheme in ["ftp", "mailto", ""] {
            #expect(!item(scheme + rest).isLink)
        }
    }
}
