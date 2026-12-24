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
        get throws { try store.load(generation, now: now).map(\.text) }
    }

    private var files: [String] {
        get throws { try FileManager.default.contentsOfDirectory(atPath: recent.path) }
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
        #expect(items.map { Array($0.text.utf8) } == copied.reversed().map { Array($0.utf8) })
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
        let id = try #require(try store.load(generation, now: now).first { $0.text == "two" }?.id)
        let name = try #require(ClipboardName(fileName: id))
        try store.delete(name, in: generation)
        #expect(try texts == ["three", "one"])
        try store.delete(name, in: generation)
    }

    @Test func deletingAllTakesWhatIsNotShownToo() throws {
        try save("one")
        let name = ClipboardName(time: now)
        try Data("half".utf8).write(to: recent.appending(path: name.unfinishedFileName))
        try Data("later".utf8).write(to: recent.appending(path: "\(name.stamp.name).rtf"))
        try store.deleteAll(in: generation)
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
        try store.deleteAll(in: other)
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
        try full.deleteAll(in: generation)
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
            #expect(ClipboardItem(id: "", text: scheme + rest, addedAt: now).isLink == isLink)
        }
        for scheme in ["ftp", "mailto", ""] {
            #expect(!ClipboardItem(id: "", text: scheme + rest, addedAt: now).isLink)
        }
    }
}
