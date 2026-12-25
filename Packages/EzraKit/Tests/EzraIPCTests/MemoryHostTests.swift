import Foundation
import Testing

@testable import EzraIPC

/// The app and the keyboards, and the folder with what was learned. The files hold plain words here, because this
/// package never looks into them.
private final class MemoryWorld {
    let processes = TwoProcesses()
    /// What the app keeps in its settings.
    var saved: MemoryOptions?

    var directory: URL { processes.directory.appending(path: "memory") }
    var keyboard: KeyboardMemoryStore { KeyboardMemoryStore(directory: directory) }
    var host: MemoryHost { host(on: ProtectedDisk()) }
    func host(on disk: ProtectedDisk) -> MemoryHost { MemoryHost(directory: directory, disk: disk) }

    init() {
        processes.launchHost()
        processes.showKeyboard()
    }

    /// The keyboard looks at what the app has said.
    var published: MemoryOptions? {
        processes.refresh()
        return processes.client.memoryOptions
    }

    func save(_ options: MemoryOptions) { saved = options }
    func publish() -> Bool {
        processes.options.memory = saved
        return processes.publishOptions()
    }

    @discardableResult func visit(on disk: ProtectedDisk = ProtectedDisk()) -> Bool {
        processes.now += 1
        return host(on: disk).visit(
            saved: saved, published: processes.host?.status.memory, now: processes.now, save: save,
            publish: publish)
    }

    @discardableResult func erase(isOn: Bool = true, on disk: ProtectedDisk = ProtectedDisk()) -> Bool {
        processes.now += 1
        return host(on: disk).erase(
            after: saved!, isOn: isOn, now: processes.now, save: save, publish: publish)
    }

    /// The learned words in the generation that the keyboard knows of.
    func type(_ text: String) throws {
        try keyboard.write(typed: Data(text.utf8), in: #require(published).generation)
    }

    /// What the keyboard finds there. Nil if it may use nothing.
    var typed: String? {
        guard let published, published.isOn, let files = (try? keyboard.read(published.generation)) ?? nil
        else {
            return nil
        }
        return files.typed.map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    /// Everything in the folder, hidden ones too.
    var names: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).sorted()
    }

    func names(in generation: Stamp) -> [String] {
        let folder = directory.appending(path: generation.name).path
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).sorted()
    }

    /// All files that still hold this text.
    func isOnDisk(_ text: String) -> Bool {
        FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)?.contains {
            ($0 as? URL).flatMap { try? Data(contentsOf: $0) }.map { String(decoding: $0, as: UTF8.self) }
                == text
        } ?? false
    }
}

@Suite struct MemoryHostTests {
    private let world = MemoryWorld()

    // MARK: The normal way

    /// Catches a keyboard that learns before the app has spoken, a second visit that starts from nothing, and a copy in a
    /// backup.
    @Test func theFirstVisitTurnsItOnAndTheSecondChangesNothing() throws {
        #expect(world.published == nil)
        #expect(world.visit())
        let options = try #require(world.published)
        #expect(options.learnsFromTyping && options.learnsFromDictation)
        #expect(world.typed == "")
        try world.type("one")
        #expect(world.visit())
        #expect(world.published == options)
        #expect(world.typed == "one")
        for folder in [world.directory, world.directory.appending(path: options.generation.name)] {
            #expect(
                try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        }
    }

    /// Each side writes its own files, and the keyboard hears of those of the app. Catches a revision that stands still:
    /// then a keyboard on the screen would not read again.
    @Test func theAppsFilesReachTheKeyboard() throws {
        world.visit()
        try world.type("one")
        let before = try #require(world.published)
        #expect(
            try world.host.write(
                yours: Data("mine".utf8), after: before, save: world.save, publish: world.publish))
        #expect(
            try world.host.write(
                spoken: Data("said".utf8), after: #require(world.saved), save: world.save,
                publish: world.publish))
        let after = try #require(world.published)
        #expect(after.generation == before.generation)
        #expect(after.revision == before.revision + 2)
        let files = MemoryFiles(typed: Data("one".utf8), spoken: Data("said".utf8), yours: Data("mine".utf8))
        #expect(try world.keyboard.read(after.generation) == files)
        #expect(try world.host.read(after.generation) == files)
    }

    /// Switching it off keeps everything, and nothing is used. Catches a switch that erases.
    @Test func offKeepsWhatIsThere() throws {
        world.visit()
        try world.type("one")
        func change(isOn: Bool? = nil, fromTyping: Bool? = nil) throws -> Bool {
            world.host.change(
                try #require(world.saved), isOn: isOn, fromTyping: fromTyping, save: world.save,
                publish: world.publish)
        }
        #expect(try change(isOn: false))
        #expect(world.published?.learnsFromTyping == false)
        #expect(world.published?.learnsFromDictation == false)
        #expect(world.typed == nil)
        #expect(try change(isOn: true, fromTyping: false))
        #expect(world.published?.learnsFromTyping == false)
        #expect(world.published?.learnsFromDictation == true)
        #expect(world.typed == "one", "what was learned from the keys is still used")
    }

    // MARK: Erasing

    /// A keyboard has not heard of it and saves again. Catches erased words that come back.
    @Test func erasedWordsDoNotComeBack() throws {
        world.visit()
        let old = try #require(world.published).generation
        try world.type("one")
        world.processes.losesSignals = true
        #expect(world.erase())
        #expect(!world.isOnDisk("one"))
        #expect(throws: (any Error).self) { try world.keyboard.write(typed: Data("one".utf8), in: old) }
        #expect(!world.isOnDisk("one"))
        #expect(world.names == [try #require(world.published).generation.name])
        #expect(world.typed == "")
    }

    /// The keyboard saves in the very moment in which its folder is retired.
    @Test func aSaveDuringTheEraseIsErasedToo() throws {
        world.visit()
        try world.type("one")
        let old = try #require(world.published).generation
        let disk = TestDisk()
        let keyboard = world.keyboard
        disk.before(.move) { try? keyboard.write(typed: Data("two".utf8), in: old) }
        #expect(world.erase(on: disk.disk))
        #expect(!world.isOnDisk("two"))
    }

    /// The app dies at each step. Catches old words in the new generation, a page that would say "erased" too early, and
    /// folders that nobody deletes.
    @Test func theAppDiesWhileItErases() throws {
        var reachedTheEnd = false
        for step in 0..<20 where !reachedTheEnd {
            let world = MemoryWorld()
            world.visit()
            try world.type("one")
            let old = try #require(world.published).generation
            let disk = TestDisk()
            disk.crash(after: step)
            let isErased = world.erase(on: disk.disk)
            #expect(isErased == !disk.hasCrashed)
            if isErased { #expect(!world.isOnDisk("one")) }
            #expect(try #require(world.published).generation > old)
            #expect(world.typed != "one", "after \(step) steps")
            reachedTheEnd = isErased

            world.processes.killHost()
            world.processes.launchHost()
            #expect(world.visit())
            #expect(world.names == [try #require(world.published).generation.name], "after \(step) steps")
            #expect(world.typed == "")
            try world.type("two")
            #expect(world.typed == "two")
        }
        #expect(reachedTheEnd)
    }

    /// With all of it off, nothing may be there. Catches an "off" that only looks like erasing.
    @Test func eraseAndTurnOff() throws {
        world.visit()
        try world.type("one")
        #expect(world.erase(isOn: false))
        #expect(!world.isOnDisk("one"))
        #expect(world.published?.isOn == false)
    }

    /// No room for one more folder. The words go all the same, and the page may not say that all is done.
    @Test func aFullDiskStillErases() throws {
        world.visit()
        try world.type("one")
        let disk = TestDisk()
        disk.fill()
        #expect(!world.erase(on: disk.disk))
        #expect(!world.isOnDisk("one"))
        #expect(world.typed == nil, "no folder: nothing is used")
        #expect(world.visit())
        #expect(world.typed == "")
    }

    // MARK: Lost settings

    /// iOS lost the app's settings, or the app was installed again over the App Group. Catches a visit that takes that for
    /// a new user and erases everything.
    @Test func lostSettingsEraseNothing() throws {
        world.visit()
        try world.type("one")
        world.saved = nil
        world.processes.killHost()
        try FileManager.default.removeItem(at: world.processes.directory.appending(path: "ipc/status.json"))
        world.processes.options.memory = nil
        world.processes.launchHost()
        #expect(world.visit())
        #expect(world.typed == "one")
    }

    /// The iPhone went off before iOS had written the settings, but the keyboard was told. Catches erased words that are
    /// used again, and "off" that is on again.
    @Test func theNewestChoiceCounts() throws {
        world.visit()
        try world.type("one")
        let old = world.saved
        world.erase(isOn: false)
        world.saved = old
        #expect(world.visit())
        #expect(world.published?.isOn == false)
        #expect(world.saved == world.published)
        #expect(!world.isOnDisk("one"))
    }

    /// Only the settings are old, and the status is gone. The later folder shows it.
    @Test func aLaterFolderIsNotErased() throws {
        world.visit()
        let old = world.saved
        world.erase()
        try world.type("two")
        world.processes.killHost()
        try FileManager.default.removeItem(at: world.processes.directory.appending(path: "ipc/status.json"))
        world.saved = old
        world.processes.options.memory = nil
        world.processes.launchHost()
        #expect(world.visit())
        #expect(world.typed == "two")
    }

    // MARK: Files

    /// A process dies at each step of a save. The old file or the new one is there, whole, and the next save sweeps up.
    @Test func aCrashWhileSavingLeavesAWholeFile() throws {
        world.visit()
        let options = try #require(world.published)
        try world.type("old")
        var results: Set<String> = []
        for step in 0..<6 {
            try world.type("old")
            let disk = TestDisk()
            disk.crash(after: step)
            let store = KeyboardMemoryStore(directory: world.directory, disk: disk.disk)
            try? store.write(typed: Data("new".utf8), in: options.generation)
            let typed = try #require(world.typed)
            #expect(["old", "new"].contains(typed))
            #expect(disk.hasCrashed == (typed == "old"))
            results.insert(typed)
            try world.type("next")
            #expect(world.names(in: options.generation) == ["typed.txt"], "after \(step) steps")
        }
        #expect(results == ["old", "new"])
    }

    /// Catches a "saved" that is none, and a keyboard that is told to read a file that was never written.
    @Test func aFileThatCannotBeWrittenChangesNothing() throws {
        world.visit()
        let before = try #require(world.published)
        let disk = TestDisk()
        disk.fill()
        #expect(throws: (any Error).self) {
            try world.host(on: disk.disk).write(
                yours: Data("mine".utf8), after: before, save: world.save, publish: world.publish)
        }
        #expect(world.published == before)
        #expect(world.saved == before)
        #expect(world.names(in: before.generation).isEmpty)
    }

    /// The app has written the file and dies before it can say so. The keyboard reads at every appearance.
    @Test func aFileWithoutASignalIsReadAtTheNextAppearance() throws {
        world.visit()
        let before = try #require(world.published)
        #expect(
            try !world.host.write(
                yours: Data("mine".utf8), after: before, save: world.save, publish: { false }))
        #expect(world.published == before)
        #expect(try world.keyboard.read(before.generation)?.yours == Data("mine".utf8))
    }

    /// While the iPhone is locked. Catches a file that counts as missing, because it would then be written over.
    @Test func aFileThatCannotBeReadIsNotMissing() throws {
        world.visit()
        try world.type("one")
        let generation = try #require(world.published).generation
        let file = world.directory.appending(path: "\(generation.name)/typed.txt").path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file)
        #expect(throws: (any Error).self) { try world.keyboard.read(generation) }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file)
        #expect(world.typed == "one")
    }

    /// Catches a file that costs the keyboard its memory, and with it the keyboard.
    @Test func aHugeFileIsNotRead() throws {
        world.visit()
        let generation = try #require(world.published).generation
        try world.keyboard.write(typed: Data(count: MemoryFolder.longestFile), in: generation)
        #expect(try world.keyboard.read(generation) != nil)
        try world.keyboard.write(typed: Data(count: MemoryFolder.longestFile + 1), in: generation)
        #expect(throws: MemoryFileError.tooLarge) { try world.keyboard.read(generation) }
    }

    // MARK: What the app says

    /// A running app that cannot read its settings takes nothing back, and its last word outlives it.
    @Test func theChoiceStaysWithoutTheApp() throws {
        world.visit()
        let options = try #require(world.published)
        world.processes.options = KeyboardOptions()
        #expect(world.processes.publishOptions())
        #expect(world.published == options)
        world.processes.killHost()
        world.processes.restartKeyboard()
        #expect(world.published == options)
    }

    /// Catches a status that a keyboard cannot read, and with it a dictation that does not work, only because of this.
    /// What nobody understands is off.
    @Test func whatALaterBuildAddsDoesNoHarm() throws {
        let stamp = Stamp(Date(timeIntervalSince1970: 1))
        let generation = String(decoding: try JSONEncoder().encode(stamp), as: UTF8.self)
        func decode(_ rest: String) throws -> MemoryOptions {
            try JSONDecoder().decode(
                MemoryOptions.self, from: Data(#"{"generation":\#(generation)\#(rest)}"#.utf8))
        }
        let strange = try decode(#","isOn":"sometimes","fromTyping":2,"revision":null,"also":[1]"#)
        #expect(!strange.isOn && !strange.fromTyping && !strange.fromDictation && strange.revision == 0)
        let full = try decode(#","isOn":true,"fromTyping":true,"fromDictation":false,"revision":7"#)
        #expect(full.learnsFromTyping && !full.learnsFromDictation && full.revision == 7)
    }
}
