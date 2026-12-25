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
    var keyboard: KeyboardMemoryStore { KeyboardMemoryStore(directory: directory, ownsSpoken: false) }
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
        let generation = try #require(published).generation
        let old = try keyboard.read(generation)?.typed
        #expect(try keyboard.write(typed: Data(text.utf8), replacing: old, in: generation))
    }

    /// The app takes a word out of its own file.
    func removeForgotten(_ word: String, on disk: ProtectedDisk = ProtectedDisk()) throws -> Bool {
        try host(on: disk).removeForgotten(after: saved!, save: save, publish: publish) { spoken, _ in
            let words = spoken.map { String(decoding: $0, as: UTF8.self).split(separator: " ") } ?? []
            guard words.contains(Substring(word)) else { return nil }
            return Data(words.filter { $0 != word }.joined(separator: " ").utf8)
        }
    }

    var spoken: String? {
        saved.flatMap { try? host.read($0.generation)?.spoken }.map { String(decoding: $0, as: UTF8.self) }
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
        #expect(throws: (any Error).self) {
            try world.keyboard.write(typed: Data("one".utf8), replacing: nil, in: old)
        }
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
        disk.before(.move) {
            _ = try? keyboard.write(typed: Data("two".utf8), replacing: Data("one".utf8), in: old)
        }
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

    /// Catches demo mode that leaves learning off, and one that lets the keyboard learn the words of a test.
    @Test func aPauseIsNoChoice() throws {
        world.visit()
        try world.type("one")
        let choice = try #require(world.saved)
        world.processes.options.memory = choice.paused
        #expect(world.processes.publishOptions())
        #expect(world.typed == nil)
        #expect(world.visit())
        #expect(world.saved == choice)
        #expect(world.published == choice)
        #expect(world.typed == "one")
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
            _ = try? store.write(
                typed: Data("new".utf8), replacing: Data("old".utf8), in: options.generation)
            let typed = try #require(world.typed)
            #expect(["old", "new"].contains(typed))
            #expect(disk.hasCrashed == (typed == "old"))
            results.insert(typed)
            try world.type("next")
            #expect(world.names(in: options.generation) == ["typed.txt"], "after \(step) steps")
        }
        #expect(results == ["old", "new"])
    }

    /// Nobody saves any more, and a forgotten word can be in what a dead process has left. Catches a leftover that stays,
    /// one that is taken from a living writer, and a process that deletes the file of the other one.
    @Test func whatADeadProcessHasLeftGoes() throws {
        world.visit()
        try world.type("one")
        let generation = try #require(world.published).generation
        let folder = world.directory.appending(path: generation.name)
        let now = Date.now
        func leave(_ file: String, secondsAgo: TimeInterval) throws {
            let url = folder.appending(path: ".\(file).\(UUID().uuidString).tmp")
            try Data("secret".utf8).write(to: url)
            try FileManager.default.setAttributes(
                [.modificationDate: now - secondsAgo], ofItemAtPath: url.path)
        }
        /// The files that are left, without their random names.
        var left: [String] {
            world.names(in: generation).filter { $0.hasSuffix(".tmp") }
                .map { String($0.dropFirst().prefix { $0 != "." }) }
        }
        for file in ["typed.txt", "spoken.txt", "yours.json"] {
            try leave(file, secondsAgo: MemoryFolder.writingLimit + 1)
            try leave(file, secondsAgo: MemoryFolder.writingLimit - 1)
            // The clock was put back since. Such a file would wait until that day.
            try leave(file, secondsAgo: -ClipboardName.clockTolerance - 1)
        }
        world.keyboard.deleteUnfinished(in: generation, now: now)
        #expect(left == ["spoken", "spoken", "spoken", "typed", "yours", "yours", "yours"])
        let before = world.published
        #expect(
            try world.host.removeForgotten(
                after: #require(world.saved), now: now, save: world.save, publish: world.publish
            ) { _, _ in nil })
        #expect(left == ["spoken", "typed", "yours"])
        #expect(world.published == before && world.typed == "one")
    }

    /// The keyboard writes the dictations. Catches a file that two processes write, and what a dead keyboard has left.
    @Test func onlyTheOwnerWritesWhatWasSpoken() throws {
        world.visit()
        let generation = try #require(world.published).generation
        #expect(try !world.keyboard.write(spoken: Data("one".utf8), replacing: nil, in: generation))
        #expect(world.spoken == nil)

        let owner = KeyboardMemoryStore(directory: world.directory, ownsSpoken: true)
        #expect(try owner.write(spoken: Data("one".utf8), replacing: nil, in: generation))
        #expect(world.spoken == "one")
        #expect(try !owner.write(spoken: Data("late".utf8), replacing: nil, in: generation))
        #expect(world.spoken == "one" && world.names(in: generation) == ["spoken.txt"])

        let url = world.directory.appending(path: "\(generation.name)/.spoken.txt.\(UUID().uuidString).tmp")
        try Data("secret".utf8).write(to: url)
        let later = Date.now + MemoryFolder.writingLimit + 1
        world.keyboard.deleteUnfinished(in: generation, now: later)
        #expect(FileManager.default.fileExists(atPath: url.path))
        owner.deleteUnfinished(in: generation, now: later)
        #expect(!FileManager.default.fileExists(atPath: url.path))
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
        let largest = Data(count: MemoryFolder.longestFile)
        #expect(try world.keyboard.write(typed: largest, replacing: nil, in: generation))
        #expect(try world.keyboard.read(generation) != nil)
        #expect(try world.keyboard.write(typed: largest + [0], replacing: largest, in: generation))
        #expect(throws: MemoryFileError.tooLarge) { try world.keyboard.read(generation) }
    }

    // MARK: Two keyboards

    /// iOS pauses a keyboard in the middle of a save, and another one learns meanwhile. Catches a save that takes back
    /// what the other one has counted, and one that leaves its unfinished file behind.
    @Test(arguments: ["one", nil]) func aSaveThatComesTooLateChangesNothing(old: String?) throws {
        world.visit()
        if let old { try world.type(old) }
        let generation = try #require(world.published).generation
        let (disk, other, data) = (TestDisk(), world.keyboard, old.map { Data($0.utf8) })
        disk.before(.write) {
            _ = try? other.write(typed: Data("other".utf8), replacing: data, in: generation)
        }
        let paused = KeyboardMemoryStore(directory: world.directory, disk: disk.disk)
        #expect(try !paused.write(typed: Data("late".utf8), replacing: data, in: generation))
        #expect(world.typed == "other")
        #expect(world.names(in: generation) == ["typed.txt"])
        #expect(try paused.write(typed: Data("both".utf8), replacing: Data("other".utf8), in: generation))
        #expect(world.typed == "both")
    }

    // MARK: Forgetting

    private func say(_ text: String) throws {
        #expect(
            try world.host.write(
                spoken: Data(text.utf8), after: #require(world.saved), save: world.save,
                publish: world.publish))
    }

    /// Catches a word that stays in the app's file, a keyboard that does not hear of it, and one that has to read
    /// everything again although nothing has changed.
    @Test func aForgottenWordLeavesTheAppsFile() throws {
        world.visit()
        #expect(try world.removeForgotten("secret"), "no file yet")
        try say("said secret")
        let before = try #require(world.published)
        #expect(try world.removeForgotten("secret"))
        #expect(world.spoken == "said")
        let after = try #require(world.published)
        #expect(after.generation == before.generation && after.revision == before.revision + 1)
        #expect(try world.removeForgotten("secret"))
        #expect(world.published == after, "nothing to do")
    }

    /// The app dies at each step. Catches half a file, and a word that nobody takes out afterwards.
    @Test func theAppDiesWhileItForgets() throws {
        var reachedTheEnd = false
        for step in 0..<10 where !reachedTheEnd {
            let world = MemoryWorld()
            world.visit()
            #expect(
                try world.host.write(
                    spoken: Data("said secret".utf8), after: #require(world.saved), save: world.save,
                    publish: world.publish))
            let disk = TestDisk()
            disk.crash(after: step)
            reachedTheEnd = (try? world.removeForgotten("secret", on: disk.disk)) == true
            #expect(reachedTheEnd == !disk.hasCrashed)
            #expect(world.spoken == (reachedTheEnd ? "said" : "said secret"), "after \(step) steps")

            world.processes.killHost()
            world.processes.launchHost()
            #expect(world.visit())
            #expect(try world.removeForgotten("secret"))
            #expect(world.spoken == "said")
            #expect(world.names(in: try #require(world.published).generation) == ["spoken.txt"])
        }
        #expect(reachedTheEnd)
    }

    /// Catches an old file that is written into the folder after an erase, and a locked iPhone that counts as "done".
    @Test func thereIsNothingToForgetWithoutAFolder() throws {
        world.visit()
        try say("said secret")
        let generation = try #require(world.published).generation
        let file = world.directory.appending(path: "\(generation.name)/spoken.txt").path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file)
        #expect(throws: (any Error).self) { try world.removeForgotten("secret") }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file)
        #expect(world.spoken == "said secret")
        try FileManager.default.removeItem(at: world.directory.appending(path: generation.name))
        let before = world.published
        #expect(try world.removeForgotten("secret"))
        #expect(world.published == before && world.names.isEmpty)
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
