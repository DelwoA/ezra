import Foundation
import Testing

@testable import EzraIPC

/// The names of the files, and what erases them. The app has nothing but this.
@Suite final class ClipboardFilesTests {
    private let directory = FileManager.default.temporaryDirectory
        .appending(path: "clipboard-\(UUID().uuidString)")
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000.123)
    private let day: TimeInterval = 24 * 60 * 60
    private var eraser: ClipboardEraser { ClipboardEraser(directory: directory) }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Puts a file there as a process would have left it.
    @discardableResult
    private func put(
        _ name: String, in generation: ClipboardStamp, folder: String = "recent"
    ) throws -> String {
        let path = "\(generation.name)/\(folder)/\(name)"
        let url = directory.appending(path: path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("a copy".utf8).write(to: url)
        return path
    }

    private func name(age: TimeInterval) -> ClipboardName { ClipboardName(time: now - age) }

    private var off: ClipboardOptions { ClipboardOptions(isOn: false, after: nil, now: now) }

    private func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: directory.appending(path: path).path)
    }

    private var generations: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).sorted()
    }

    // MARK: Names

    /// Catches a change of the format. The files of an earlier build are on the phone, and a name that cannot be
    /// read any more would be deleted at once.
    @Test func theFormatOfAName() throws {
        let file = "1778307200123-E621E1F8-C36C-495A-93FC-0C247A3E6E5F.txt"
        let name = try #require(ClipboardName(fileName: file))
        #expect(abs(name.stamp.time.timeIntervalSince(now)) < 0.002)
        #expect(name.stamp.id == UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F"))
        #expect(name.kind == ClipboardName.text)
        #expect(name.fileName == file)
        #expect(name.unfinishedFileName == ".\(file).tmp")
    }

    /// Catches a time that is made up from half a name. Such a file would stay, and nobody would know how long.
    @Test(
        arguments: [
            "", ".", "x", ".DS_Store", "E621E1F8-C36C-495A-93FC-0C247A3E6E5F.txt",
            "1778307200123.txt", "1778307200123-1234.txt",
            "1778307200123-E621E1F8-C36C-495A-93FC-0C247A3E6E5F",
            "-1778307200123-E621E1F8-C36C-495A-93FC-0C247A3E6E5F.txt",
            "+1778307200123-E621E1F8-C36C-495A-93FC-0C247A3E6E5F.txt",
            "99999999999999999999999-E621E1F8-C36C-495A-93FC-0C247A3E6E5F.txt",
        ])
    func aNameFromSomewhereElseHasNoTime(file: String) {
        #expect(ClipboardName(fileName: file) == nil)
        #expect(ClipboardName.dueDate(ofFile: file, lifetime: .week, now: now) == nil)
    }

    /// Catches an order that follows the clock. After it was set back, the keyboard would take the new history
    /// for the old one.
    @Test func aNewGenerationIsNewerEvenIfTheClockWasSetBack() {
        let first = ClipboardOptions(isOn: true, after: nil, now: now)
        let second = ClipboardOptions(isOn: false, after: first, now: now - 30 * day)
        let third = ClipboardOptions(isOn: true, after: second, now: now - 30 * day)
        #expect(first.generation < second.generation)
        #expect(second.generation < third.generation)
    }

    // MARK: What is over its time

    /// Catches a text that outlives the promise, and one that goes early.
    @Test(arguments: [(ClipboardOptions.Lifetime.hour, 3600), (.day, 86_400), (.week, 604_800)])
    func aCopyGoesWhenItsTimeIsOver(lifetime: ClipboardOptions.Lifetime, seconds: TimeInterval) throws {
        let copy = name(age: 0)
        let path = try put(copy.fileName, in: ClipboardStamp(now))
        let due = copy.stamp.time + seconds
        #expect(eraser.sweep(lifetime: lifetime, now: due - 1).next == due)
        #expect(exists(path))
        #expect(eraser.sweep(lifetime: lifetime, now: due).next == nil)
        #expect(!exists(path))
    }

    /// Catches a new choice that is longer than `longest`. An app that cannot read the choice yet would erase copies
    /// too early.
    @Test func noChoiceIsLongerThanTheLongest() {
        #expect(
            ClipboardOptions.Lifetime.allCases.max { $0.seconds < $1.seconds }
                == ClipboardOptions.Lifetime.longest)
    }

    /// Catches 24 hours that are really 48, because the time of the folder or of the newest copy counts for all.
    /// Only the app is opened here, and it has not said anything about the clipboard.
    @Test func eachCopyHasItsOwn24Hours() throws {
        let generation = ClipboardStamp(now - 2 * day)
        let old = try put(name(age: day + 1).fileName, in: generation)
        let young = name(age: day - 60)
        let path = try put(young.fileName, in: generation)
        #expect(eraser.sweep(now: now) == young.stamp.time + day, "the next one is due in a minute")
        #expect(!exists(old))
        #expect(exists(path))
    }

    /// Catches text that stays because it belongs to a generation that nobody follows any more, and a sweep that
    /// takes what does not expire.
    @Test func everyGenerationIsSwept() throws {
        let generations = [ClipboardStamp(now - 3 * day), ClipboardStamp(now)]
        let old = try generations.map { try put(name(age: day).fileName, in: $0) }
        let young = try generations.map { try put(name(age: 5).fileName, in: $0) }
        let pinned = try put(name(age: 9 * day).fileName, in: generations[1], folder: "pinned")
        #expect(eraser.sweep(now: now) == name(age: 5).stamp.time + day, "a pinned copy is never due")
        #expect(!old.contains(where: exists))
        #expect(young.allSatisfy(exists))
        #expect(exists(pinned))
    }

    /// Catches a copy that stays for years because the clock was wrong when it was added or was set back since.
    /// iOS corrects the clock by a few seconds, and that must not cost a copy.
    @Test func aCopyFromTheFutureGoes() throws {
        let generation = ClipboardStamp(now)
        let wrong = try put(name(age: -61).fileName, in: generation)
        let nearly = try put(name(age: -59).fileName, in: generation)
        eraser.sweep(now: now)
        #expect(!exists(wrong))
        #expect(exists(nearly))
    }

    /// Catches half a text that nobody ever deletes, and a sweep of the app that cuts off a save of the keyboard.
    @Test func aHalfWrittenCopyGoesAfterTenMinutes() throws {
        let generation = ClipboardStamp(now)
        let dead = try put(name(age: 600).unfinishedFileName, in: generation)
        let running = name(age: 599)
        let path = try put(running.unfinishedFileName, in: generation)
        #expect(eraser.sweep(now: now) == running.stamp.time + 600)
        #expect(!exists(dead))
        #expect(exists(path))
    }

    @Test func aFileWithoutATimeGoes() throws {
        let generation = ClipboardStamp(now)
        let paths = try ["notes.txt", ".hidden", ".half.tmp"].map { try put($0, in: generation) }
        eraser.sweep(now: now)
        #expect(!paths.contains(where: exists))
    }

    /// A later build keeps images as folders. Catches an older build that keeps them for ever.
    @Test func anUnknownKindStillExpires() throws {
        let generation = ClipboardStamp(now)
        let stamps = [name(age: day), name(age: 60)].map(\.stamp.name)
        let paths = stamps.map { "\(generation.name)/recent/\($0).image" }
        for path in paths {
            try FileManager.default.createDirectory(
                at: directory.appending(path: path), withIntermediateDirectories: true)
            try Data("a picture".utf8).write(to: directory.appending(path: path).appending(path: "original"))
        }
        eraser.sweep(now: now)
        #expect(!exists(paths[0]))
        #expect(exists(paths[1]))
    }

    // MARK: Erasing a generation

    @Test func nothingIsThereAtFirst() throws {
        #expect(eraser.sweep(now: now) == nil)
        try eraser.erase(retiredBy: off)
        try eraser.erase(retiredBy: ClipboardOptions(isOn: true, after: nil, now: now))
        #expect(generations.isEmpty, "the app makes no folder")
    }

    /// Catches private text on the disk after switching off or clearing, also text that was half written.
    @Test func erasingLeavesOnlyTheGenerationThatCounts() throws {
        let options = ClipboardOptions(isOn: true, after: nil, now: now)
        let current = options.generation
        let kept = try put(name(age: 5).fileName, in: current)
        for age in [1, 2] {
            let old = ClipboardStamp(now - Double(age) * day)
            try put(name(age: 5).fileName, in: old)
            try put(name(age: 5).unfinishedFileName, in: old)
            try put(name(age: 5).fileName, in: old, folder: "pinned")
        }
        try put("x", in: ClipboardStamp(now + day))
        try eraser.erase(retiredBy: options)
        #expect(generations == [current.name], "the app's own word is the newest, whatever the names say")
        #expect(exists(kept))
        try eraser.erase(retiredBy: off)
        #expect(generations.isEmpty)
        try eraser.erase(retiredBy: off)
    }

    /// Catches a keyboard that iOS had paused, and that then follows an old status: it would erase the history that
    /// another keyboard has begun since. That one is made only once, so the history would stay off.
    @Test func aKeyboardWithOldNewsSparesWhatIsNewer() throws {
        let known = ClipboardStamp(now)
        let older = try put(name(age: 5).fileName, in: ClipboardStamp(now - 1))
        let newer = try put(name(age: 5).fileName, in: ClipboardStamp(after: known, now: now))
        let foreign = directory.appending(path: "from-a-later-build")
        try FileManager.default.createDirectory(at: foreign, withIntermediateDirectories: true)
        try eraser.erase(before: known)
        #expect(!exists(older))
        #expect(exists(newer))
        #expect(exists("from-a-later-build"))
    }

    /// The process dies before each change that erasing makes. Catches a folder that is half erased and still
    /// counts, and text in a hidden folder that nobody deletes.
    @Test func aCrashWhileErasingLeavesNothingToRead() throws {
        var crashes = 0
        while true {
            let old = ClipboardStamp(now - day)
            let path = try put(name(age: 5).fileName, in: old)
            let disk = TestDisk()
            disk.crash(after: crashes)
            try? ClipboardEraser(directory: directory, disk: disk.disk).erase(retiredBy: off)
            guard disk.hasCrashed else { break }
            if crashes > 0 {
                #expect(!exists(old.name), "nobody can save into it or show it")
                #expect(!generations.isEmpty, "this crash was before the deletion")
                eraser.sweep(now: now)
            } else {
                #expect(exists(path), "nothing has happened yet")
                try eraser.erase(retiredBy: off)
            }
            #expect(generations.isEmpty)
            crashes += 1
        }
        #expect(crashes == 2, "one step to hide the folder, one to delete it")
        #expect(generations.isEmpty)
    }

    /// The app and a keyboard erase the same folder at the same moment. Catches an app that says it could not
    /// finish, although nothing is left.
    @Test(arguments: [ClipboardDisk.Change.move, .delete])
    func anotherProcessThatErasesFasterIsNoFailure(change: ClipboardDisk.Change) throws {
        try put(name(age: 5).fileName, in: ClipboardStamp(now - day))
        let other = eraser
        let off = off
        let disk = TestDisk()
        disk.before(change) { try? other.erase(retiredBy: off) }
        try ClipboardEraser(directory: directory, disk: disk.disk).erase(retiredBy: off)
        #expect(generations.isEmpty)
    }

    /// Catches Clear all and "off" that do nothing on an iPhone without any room.
    @Test func aFullDiskStillLosesTheHistory() throws {
        try put(name(age: 5).fileName, in: ClipboardStamp(now - day))
        let disk = TestDisk()
        disk.fill()
        try ClipboardEraser(directory: directory, disk: disk.disk).erase(retiredBy: off)
        #expect(generations.isEmpty)
    }

    /// Catches "erased" on the screen while something is left, and one failure that keeps all the rest.
    @Test func aFailureIsReportedAndDoesNotKeepTheOthers() throws {
        let stuck = ClipboardStamp(now - day)
        try put(name(age: 5).fileName, in: stuck)
        try put(name(age: 5).fileName, in: ClipboardStamp(now - 2 * day))
        try put(name(age: 5).fileName, in: ClipboardStamp(now))
        let folder = directory.appending(path: stuck.name).appending(path: "recent").path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        #expect(throws: (any Error).self) { try eraser.erase(retiredBy: off) }

        let left = try #require(generations.first)
        #expect(generations.count == 1)
        #expect(left.hasPrefix("."), "it does not count as a history any more")
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o700], ofItemAtPath: directory.appending(path: "\(left)/recent").path)
        eraser.sweep(now: now)
        #expect(generations.isEmpty)
    }
}
