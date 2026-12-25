import EzraFormatting
import Foundation
import Testing

@testable import EzraIPC
@testable import EzraMemory

/// The app with its settings and its glossary, a keyboard, and the folder with what was learned.
@MainActor private final class LibraryWorld {
    let processes = TwoProcesses()
    var saved: MemoryOptions?
    var glossary: [Glossary.Entry]? = []
    var glossaryIsFull = false
    private(set) var library: MemoryLibrary

    var directory: URL { processes.directory.appending(path: "memory") }

    init() {
        library = Self.makeLibrary(in: processes.directory, on: ProtectedDisk())
        processes.launchHost()
        processes.showKeyboard()
        connect()
    }

    private static func makeLibrary(in directory: URL, on disk: ProtectedDisk) -> MemoryLibrary {
        MemoryLibrary(
            host: MemoryHost(directory: directory.appending(path: "memory"), disk: disk),
            vocabulary: Vocabulary(words: Data("and 200\nhello 150\nthe 220\n".utf8), nextWords: Data()))
    }

    /// The app ends, and starts again.
    func restart(on disk: ProtectedDisk = ProtectedDisk()) {
        processes.killHost()
        library = Self.makeLibrary(in: processes.directory, on: disk)
        connect()
        processes.launchHost()
    }

    /// Weak, because reading goes on for a moment after a test has ended.
    private func connect() {
        library.connection = .init(
            saved: { [weak self] in self?.saved },
            published: { [weak self] in self?.processes.host?.status.memory },
            save: { [weak self] in self?.saved = $0 }, publish: { [weak self] in self?.publish() ?? false },
            glossary: { [weak self] in self?.glossary },
            saveGlossary: { [weak self] in
                if self?.glossaryIsFull == true { throw CocoaError(.fileWriteOutOfSpace) }
                self?.glossary = $0
            })
        processes.learn = { [weak self] text in MainActor.assumeIsolated { self?.library.learn(text) } }
    }

    func publish() -> Bool {
        processes.options.memory = saved
        return processes.publishOptions()
    }

    func visit() async {
        processes.now += 1
        library.visit(published: processes.host?.status.memory, now: processes.now, publish: publish)
        await library.refresh()
    }

    /// From the tap on the microphone until the app has dealt with the text.
    func dictate(_ text: String) async {
        processes.startRecording()
        processes.finishRecording(text: text)
        processes.refresh()
        processes.runHost()
        await library.finish()
        await library.refresh()
    }

    private var nextFiller = 0
    /// Other words that never come twice, so that the next use of a word counts.
    func fillers(_ count: Int = 40) -> String {
        defer { nextFiller += count }
        let letters = Array("bcdfghklmnprst")
        return (nextFiller..<(nextFiller + count)).map { number in
            "v\(letters[number % 14])a\(letters[number / 14 % 14])e\(letters[number / 196 % 14])o."
        }.joined(separator: " ")
    }

    /// Dictates a word until the file says it openly.
    func teach(_ word: String, times: Int = 2) async {
        for _ in 0..<times { await dictate("\(word). \(fillers())") }
    }

    func item(_ text: String) -> MemoryItem? { library.items.first { $0.text == text } }

    var spokenFile: Data? { file("spoken.txt") }
    func file(_ name: String) -> Data? { try? Data(contentsOf: url(name)) }
    func url(_ name: String) -> URL {
        directory.appending(path: "\(library.options?.generation.name ?? "")/\(name)")
    }

    /// How many words the app has counted. The last field of the first line.
    var spokenWords: Int {
        let first = String(decoding: spokenFile ?? Data(), as: UTF8.self).split(separator: "\n").first
        return first?.split(separator: " ").last.flatMap { Int($0) } ?? 0
    }

    /// Whether any file says this openly, in whatever generation.
    func isAnywhere(_ word: String) -> Bool {
        FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)?.contains {
            ($0 as? URL).flatMap { try? Data(contentsOf: $0) }.map { String(decoding: $0, as: UTF8.self) }?
                .contains(" \(word) ") == true
        } ?? false
    }
}

@MainActor @Suite struct MemoryLearningTests {
    private let world = LibraryWorld()

    /// The whole way, from the microphone to the page. Catches a text that is lost between the two, and a keyboard that
    /// does not hear of the new file.
    @Test func whatWasDictatedIsOnThePage() async throws {
        await world.visit()
        let before = try #require(world.saved)
        await world.teach("kohomada", times: 3)
        let item = try #require(world.item("kohomada"))
        #expect((item.typed, item.spoken) == (0, 3))
        #expect(item.isQuestion, "nobody has typed it, so it may be a mistake")
        world.processes.refresh()
        #expect(world.processes.client.memoryOptions?.revision == before.revision + 3)
    }

    /// Catches a dictation that stays on the iPhone because its words cannot be counted. `TwoProcesses` checks the order.
    @Test func aFullDiskKeepsNoText() async throws {
        await world.visit()
        await world.teach("kohomada")
        let before = world.spokenFile
        let disk = TestDisk()
        world.restart(on: disk.disk)
        await world.visit()
        disk.fill()
        await world.dictate("the last one")
        #expect(!world.processes.isOnDisk("the last one"))
        #expect(world.spokenFile == before)
        #expect(!world.library.isUnfinished, "nobody has to hear of it")
        disk.fill(false)
        await world.dictate("hello again")
        #expect(world.spokenWords > 0)
        #expect(world.spokenFile != before)
    }

    /// iOS ends the app before each change to the disk. Catches a file that is neither the old one nor the new one, and a
    /// dictation that counts twice.
    @Test func theAppDiesWhileItCounts() async throws {
        var reachedTheEnd = false
        for step in 0..<10 where !reachedTheEnd {
            let world = LibraryWorld()
            await world.visit()
            await world.teach("kohomada")
            let words = world.spokenWords
            let disk = TestDisk()
            world.restart(on: disk.disk)
            await world.visit()
            disk.crash(after: step)
            await world.dictate("hello and hello")
            #expect(!world.processes.isOnDisk("hello and hello"), "after \(step) steps")
            reachedTheEnd = !disk.hasCrashed
            #expect(world.spokenWords == words + (reachedTheEnd ? 3 : 0), "after \(step) steps")

            world.restart()
            await world.visit()
            await world.library.finish()
            #expect(world.library.state == .open)
            #expect(world.spokenWords == words + (reachedTheEnd ? 3 : 0), "counted twice")
            #expect(world.item("kohomada")?.spoken == 2)
            await world.dictate("hello")
            #expect(world.spokenWords == words + (reachedTheEnd ? 4 : 1), "half a file is in the way")
        }
        #expect(reachedTheEnd)
    }

    /// The user erases everything while the last dictation is being counted. Catches words that come back.
    @Test(arguments: [false, true]) func whatIsErasedDoesNotComeBack(hasCounted: Bool) async throws {
        await world.visit()
        await world.teach("kohomada")
        if hasCounted {
            world.library.hasCounted = { [world] in
                world.library.hasCounted = {}
                #expect(world.library.erase(now: world.processes.now))
            }
            await world.dictate("kohomada and more")
        } else {
            world.library.learn("kohomada and more")
            #expect(world.library.erase(now: world.processes.now))
        }
        await world.library.finish()
        #expect(world.spokenFile == nil)
        #expect(!world.isAnywhere("kohomada"))
        // It has forgotten the first use too, so one more is not the second.
        await world.dictate("kohomada")
        #expect(!world.isAnywhere("kohomada"))
    }

    /// Two words that came together once are only in the app's memory. Catches an erase that leaves them there, so that
    /// the next time counts as the second.
    @Test func whatOnlyTheAppKnowsIsErasedToo() async throws {
        await world.visit()
        await world.dictate("kohomada machan. \(world.fillers())")
        #expect(world.library.erase(now: world.processes.now))
        for _ in 0..<2 { await world.dictate("kohomada. machan. \(world.fillers())") }
        await world.dictate("kohomada machan")
        #expect(world.isAnywhere("kohomada") && world.isAnywhere("machan"))
        #expect(!world.isAnywhere("kohomada machan"))
    }

    /// Catches a file that was counted before the user changed something, and takes that back.
    @Test func aChangeWhileItCountsStays() async throws {
        await world.visit()
        await world.teach("kohomada")
        let words = world.spokenWords
        let item = try #require(world.item("kohomada"))
        world.library.hasCounted = { [world] in
            world.library.hasCounted = {}
            #expect(throws: Never.self) { try world.library.forget(item) }
        }
        await world.dictate("kohomada and more")
        #expect(world.spokenWords == words + 3, "the text counts once")
        #expect(!world.isAnywhere("kohomada"))
        #expect(world.item("kohomada") == nil)
    }

    /// Catches a switch that only looks as if it were off.
    @Test func whileItIsOffNothingIsLearned() async throws {
        await world.visit()
        world.library.change(fromDictation: false)
        await world.dictate("hello and hello")
        #expect(world.spokenFile == nil)
        world.library.change(isOn: false, fromDictation: true)
        await world.dictate("hello and hello")
        #expect(world.spokenFile == nil)
        world.library.change(isOn: true)
        world.library.hasCounted = { [world] in
            world.library.hasCounted = {}
            world.library.change(isOn: false)
        }
        await world.dictate("hello and hello")
        #expect(world.spokenFile == nil, "it was switched off in the last moment")
    }

    /// The iPhone went off before iOS had written the settings. The app starts and finds a dictation before it comes to
    /// the screen. Catches an old "on" that takes the place of a newer "off".
    @Test func anOldChoiceDoesNotComeBack() async throws {
        await world.visit()
        let old = world.saved
        world.library.change(isOn: false)
        world.saved = old
        await world.dictate("hello and hello")
        #expect(world.spokenFile == nil)
        await world.visit()
        #expect(world.library.options?.isOn == false)
        #expect(world.saved?.isOn == false)
    }
}

@MainActor @Suite struct MemoryPageStateTests {
    private let world = LibraryWorld()

    /// Catches an update from a build that knew nothing of this and now shows an error.
    @Test func theFirstVisitAfterAnUpdateIsQuiet() async throws {
        #expect(world.library.options == nil)
        await world.visit()
        #expect(world.library.state == .open)
        #expect(world.library.items.isEmpty)
        #expect(!world.library.isUnfinished)
        #expect(world.library.options?.learnsFromDictation == true)
    }

    /// Catches a page that writes over the user's own words because it cannot read them, and a dictation that does.
    @Test func damagedWordsOfTheUserStayUntilHeErases() async throws {
        await world.visit()
        try Data("{\"v\":1,".utf8).write(to: world.url("yours.json"))
        await world.library.refresh()
        #expect(world.library.state == .damaged)
        #expect(throws: MemoryLibrary.Problem.notSaved) { try world.library.add("machan") }
        await world.dictate("hello and hello")
        #expect(world.file("yours.json") == Data("{\"v\":1,".utf8))
        #expect(world.spokenFile == nil)
        #expect(world.library.erase(now: world.processes.now))
        await world.library.finish()
        #expect(world.library.state == .open)
        try world.library.add("machan")
    }

    @Test(arguments: ["typed.txt", "spoken.txt", "yours.json"])
    func filesOfALaterBuildAreLeftAlone(name: String) async throws {
        await world.visit()
        let later = Data((name == "yours.json" ? "{\"v\":2}" : "memory 2 of a kind\n").utf8)
        try later.write(to: world.url(name))
        await world.library.refresh()
        #expect(world.library.state == .newerVersion)
        #expect(throws: MemoryLibrary.Problem.notSaved) { try world.library.add("machan") }
        await world.dictate("hello and hello")
        #expect(world.file(name) == later)
        // The other way out, besides an update.
        #expect(world.library.erase(now: world.processes.now))
        await world.library.finish()
        #expect(world.library.state == .open)
        try world.library.add("machan")
    }

    /// As while the iPhone is locked. Catches a page that says "nothing learned yet", and one that stays like that.
    @Test func closedFilesAreNotMissing() async throws {
        await world.visit()
        try world.library.add("machan")
        let path = world.url("yours.json").path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: path)
        await world.library.refresh()
        #expect(world.library.state == .closed)
        #expect(world.library.items.isEmpty)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        await world.library.refresh()
        #expect(world.library.state == .open)
        #expect(world.item("machan") != nil)
    }

    /// iOS ends the app at each step of the erase. Catches a page that says "erased" too early, and a next start that
    /// leaves something behind or shows it.
    @Test func anEraseThatIsCutOffIsFinishedLater() async throws {
        var reachedTheEnd = false
        for step in 0..<20 where !reachedTheEnd {
            let world = LibraryWorld()
            await world.visit()
            await world.teach("kohomada")
            try world.library.add("machan")
            let disk = TestDisk()
            world.restart(on: disk.disk)
            await world.visit()
            disk.crash(after: step)
            let isErased = world.library.erase(isOn: false, now: world.processes.now)
            #expect(isErased == !disk.hasCrashed, "after \(step) steps")
            #expect(world.library.isUnfinished == !isErased)
            #expect(world.library.state == (isErased ? .open : .unread), "the page goes away for a moment")
            #expect(world.library.items.isEmpty)
            reachedTheEnd = isErased

            world.restart()
            await world.visit()
            #expect(!world.library.isUnfinished)
            #expect(world.library.state == .open)
            #expect(world.library.items.isEmpty)
            #expect(world.library.options?.isOn == false)
            #expect(!world.isAnywhere("kohomada"), "after \(step) steps")
            #expect(world.file("yours.json") == nil)
        }
        #expect(reachedTheEnd)
    }
}

@MainActor @Suite struct MemoryEditTests {
    private let world = LibraryWorld()

    /// Catches a "Saved" that is on the screen before the file is there, or without it.
    @Test func withoutRoomNothingIsSaved() async throws {
        let disk = TestDisk()
        world.restart(on: disk.disk)
        await world.visit()
        disk.fill()
        #expect(throws: MemoryLibrary.Problem.notSaved) { try world.library.add("machan") }
        #expect(world.library.lastChange == nil)
        await world.library.finish()
        #expect(world.library.items.isEmpty)
        disk.fill(false)
        try world.library.add("machan")
        await world.library.finish()
        #expect(world.item("machan")?.isAddedByUser == true)
        #expect(world.library.lastChange?.kind == .saved)
    }

    /// Catches an undo that takes back only a part: the spelling, but not what was counted for it or the glossary.
    @Test func undoTakesBackACorrection() async throws {
        await world.visit()
        world.glossary = [.init(spoken: "whisper kit", replacement: "WhisperKit")]
        await world.teach("Carsun", times: 3)
        let item = try #require(world.library.items.questions.first)
        try world.library.save(item, as: " Karsten ", isPinned: true, inDictations: true)
        await world.library.finish()
        let corrected = try #require(world.item("Karsten"))
        #expect(corrected.spoken == 3)
        #expect(corrected.isPinned && corrected.isShown && !corrected.isQuestion)
        #expect(world.glossary?.last == .init(spoken: item.text, replacement: "Karsten"))
        #expect(world.library.lastChange?.kind == .saved)

        try world.library.undo()
        await world.library.finish()
        #expect(world.item("Karsten") == nil)
        #expect(world.library.items.questions == [item])
        #expect(world.glossary?.count == 1)
        #expect(world.library.lastChange == nil, "an undo is not undone")
        // Also for the next start, and for the keyboard.
        world.restart()
        await world.visit()
        #expect(world.library.items.questions == [item])
    }

    @Test func undoBringsBackWhatWasForgotten() async throws {
        await world.visit()
        await world.teach("kohomada", times: 3)
        let item = try #require(world.item("kohomada"))
        try world.library.forget(item)
        #expect(world.item("kohomada") == nil, "the row goes at once")
        #expect(world.library.lastChange?.kind == .forgotten)
        await world.library.finish()
        #expect(world.item("kohomada") == nil)
        try world.library.undo()
        await world.library.finish()
        #expect(world.item("kohomada") == item)
    }

    /// The keyboard has the word by then. Catches an error that hides this, and a "Saved" that hides the rest.
    @Test func aGlossaryThatFailsIsNamed() async throws {
        await world.visit()
        await world.teach("Carsun", times: 3)
        let item = try #require(world.library.items.questions.first)
        world.glossaryIsFull = true
        try world.library.save(item, as: "Karsten", isPinned: false, inDictations: true)
        #expect(world.library.lastChange?.kind == .savedWithoutGlossary)
        await world.library.finish()
        #expect(world.item("Karsten") != nil)
        #expect(world.glossary?.isEmpty == true)
    }

    /// Catches a second entry for the same word, and an answer that a pin cannot be added to it.
    @Test func whatIsThereIsNotAddedTwice() async throws {
        await world.visit()
        try world.library.add("ela  machan")
        await world.library.finish()
        #expect(throws: MemoryLibrary.Problem.isThereAlready("ela machan")) {
            try world.library.add("Ela machan ")
        }
        try world.library.add("ela machan", isPinned: true)
        await world.library.finish()
        #expect(world.library.items.map(\.text) == ["ela machan"])
        #expect(world.item("ela machan")?.isPinned == true)
    }

    @Test func whatCannotBeSavedSaysWhy() async throws {
        await world.visit()
        #expect(throws: MemoryLibrary.Problem.empty) { try world.library.add("  ") }
        #expect(throws: MemoryLibrary.Problem.tooLong) { try world.library.add("a b c d e f g") }
        #expect(world.file("yours.json") == nil)
    }
}
