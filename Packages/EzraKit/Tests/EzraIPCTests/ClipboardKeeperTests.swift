import Foundation
import Synchronization
import Testing

@testable import EzraIPC

/// iOS's clipboard as the keyboard meets it. The test answers iOS's question, and says how slow iOS is.
@MainActor
private final class TestPasteboard: PasteboardSource {
    var world: ClipboardWorld
    /// Whether iOS asks the user before it gives anything away.
    var asks = false
    /// Whether iOS takes its time also for what it gives away freely.
    var isSlow = false
    /// The same, but what it says is from before.
    var isLate = false
    /// How often the keyboard has looked at all.
    private(set) var glances = 0
    /// How often it wanted to know more than the count and the number of items.
    private(set) var looks = 0
    private(set) var reads = 0
    /// Whether iOS has taken the keyboard away, and only its keeper is left.
    var isAlone = false
    /// What happens right after iOS has told the facts, once.
    var afterFacts: (() -> Void)?
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(_ world: ClipboardWorld) { self.world = world }

    var isWaiting: Bool { !waiting.isEmpty }

    func facts(unlike known: PasteboardFacts?) async -> PasteboardFacts? {
        glances += 1
        let facts = world.facts
        if let known, (known.change, known.itemCount) == (facts.change, facts.itemCount) { return nil }
        looks += 1
        if isLate {
            await withCheckedContinuation { waiting.append($0) }
            isLate = false
            return facts
        }
        if isSlow { await withCheckedContinuation { waiting.append($0) } }
        defer {
            afterFacts?()
            afterFacts = nil
        }
        return world.facts
    }

    func read() async -> PasteboardReading {
        reads += 1
        if asks { await withCheckedContinuation { waiting.append($0) } }
        return world.reading
    }

    func put(_ picture: ClipboardPicture) async -> Int { world.put(picture) }

    /// The user answers, or iOS is ready.
    func answer() {
        for continuation in waiting { continuation.resume() }
        waiting = []
    }
}

/// Time stands still until the test lets the keyboard wake up.
@MainActor
private final class TestClock {
    /// One wait of the keyboard. It counts as over as soon as the keyboard cancels it, and not only when its task has
    /// had a turn: on a busy Mac that can be much later.
    private final class Sleep: Sendable {
        let seconds: TimeInterval
        let isCancelled = Mutex(false)
        init(_ seconds: TimeInterval) { self.seconds = seconds }
    }

    private var current: Sleep?
    private var alarm: AsyncStream<Void>.Continuation?

    /// How long the keyboard wants to wait now. Nil if it waits for nothing.
    var pause: TimeInterval? {
        guard let current, !current.isCancelled.withLock({ $0 }) else { return nil }
        return current.seconds
    }

    func sleep(_ seconds: TimeInterval) async throws {
        try Task.checkCancellation()
        let (stream, alarm) = AsyncStream.makeStream(of: Void.self)
        let sleep = Sleep(seconds)
        (current, self.alarm) = (sleep, alarm)
        await withTaskCancellationHandler {
            // Also ends when the task is cancelled.
            for await _ in stream { break }
        } onCancel: {
            sleep.isCancelled.withLock { $0 = true }
        }
        try Task.checkCancellation()
    }

    func ring() {
        alarm?.yield()
        (current, alarm) = (nil, nil)
    }
}

/// One keyboard process with its keeper, in a world with files that are real.
@MainActor
private struct Desk {
    let world: ClipboardWorld
    let pasteboard: TestPasteboard
    let clock = TestClock()
    let keeper: ClipboardKeeper

    /// - Parameter other: a keyboard that is there already.
    init(isOn: Bool? = true, beside other: Desk? = nil) {
        world = other?.world ?? ClipboardWorld()
        if other == nil, let isOn { world.processes.changeClipboard(isOn: isOn) }
        pasteboard = TestPasteboard(world)
        keeper = ClipboardKeeper(
            client: world.makeKeyboard(world.disk), pasteboard: pasteboard,
            surroundings: { [world, pasteboard] in pasteboard.isAlone ? nil : world.surroundings },
            now: { [world] in world.now },
            sleep: { [clock] in try await clock.sleep($0) })
    }

    /// What the controller does when the keyboard comes on the screen.
    func appear() async {
        keeper.follow(world.published)
        keeper.appear()
        await settle()
    }

    func open() async {
        keeper.open()
        await settle()
    }

    func close() async {
        keeper.close()
        await settle()
    }

    /// The keyboard has waited as long as it wanted.
    func pass(_ seconds: TimeInterval? = nil) async {
        await settle()
        world.now += seconds ?? clock.pause ?? 0
        clock.ring()
        await settle()
    }

    /// Until nothing more happens without the user.
    func settle() async {
        var step: Task<Void, Never>?
        repeat {
            for _ in 0..<20 { await Task.yield() }
            while !Task.isCancelled, isBusy { try? await Task.sleep(for: .milliseconds(1)) }
            step = keeper.lastStep
            await step?.value
            // The step may have begun another wait or another look.
        } while !Task.isCancelled && (isBusy || keeper.lastStep != step)
    }

    /// Whether a look runs, or the keyboard's next wait has not begun. A bell that rings before that wakes nobody.
    private var isBusy: Bool {
        keeper.running != nil && !pasteboard.isWaiting || keeper.pause != nil && clock.pause == nil
    }

    var cards: [String]? {
        guard case .items(let items) = keeper.content else { return nil }
        return items.map { $0.text ?? "a picture" }
    }

    func tap(_ index: Int) {
        guard case .items(let items) = keeper.content else { return }
        keeper.add(items[index].id)
    }

    /// The first copy is in the history, and the panel is closed. The copy was made in the app itself, so the keyboard
    /// does not know yet whether iOS asks.
    static func keeping(_ text: String = "one") async -> Desk {
        let desk = Desk()
        await desk.appear()
        desk.world.copyInApp(text)
        await desk.open()
        await desk.close()
        return desk
    }

    /// The same with a copy from another app. The user has allowed them for good, and the keyboard knows.
    static func readingByItself(_ text: String = "one") async -> Desk {
        let desk = Desk()
        await desk.appear()
        desk.world.copy(text)
        await desk.open()
        await desk.close()
        return desk
    }

    var items: [ClipboardItem] {
        guard case .items(let items) = keeper.content else { return [] }
        return items
    }
}

/// When the keyboard looks, what the panel shows, and when copies go. What may be read is tested in
/// `ClipboardClientTests`.
@MainActor
// For a test that hangs. They all share the main thread, and on a busy GitHub Mac a sound one has needed a minute.
@Suite(.timeLimit(.minutes(5)))
struct ClipboardKeeperTests {
    private static let day: TimeInterval = 24 * 60 * 60

    // MARK: Opening

    /// Catches a panel that stays empty behind iOS's question, for as long as the user thinks about it.
    @Test func whatIsKeptIsThereBeforeIOSAsks() async {
        let desk = await Desk.keeping("one")
        desk.world.copy("two")
        desk.pasteboard.asks = true
        await desk.open()
        #expect(desk.pasteboard.isWaiting)
        #expect(desk.cards == ["one"])
        desk.pasteboard.answer()
        await desk.settle()
        #expect(desk.cards == ["two", "one"])
    }

    /// Catches copied text that comes back into memory with an answer after the panel has closed, and a copy that is
    /// lost because the answer came late.
    @Test(arguments: [true, false])
    func aLateAnswerOnlyChangesTheFiles(isKeyboardGone: Bool) async {
        let desk = Desk()
        await desk.appear()
        desk.world.copy("one")
        desk.pasteboard.asks = true
        await desk.open()
        if isKeyboardGone { desk.keeper.disappear() } else { desk.keeper.close() }
        desk.pasteboard.answer()
        await desk.settle()
        #expect(desk.keeper.content == nil)
        #expect(desk.world.textsOnDisk == ["one"])
        await desk.appear()
        await desk.open()
        #expect(desk.cards == ["one"])
        #expect(desk.pasteboard.reads == 1)
    }

    /// Catches copied text that comes back into memory because the panel closed while the files were being read.
    @Test func nothingIsShownAfterClosingDuringTheReading() async throws {
        let desk = await Desk.keeping("one")
        let (disk, keeper, folder) = (desk.world.disk, desk.keeper, desk.world.directory)
        // Each sweep deletes what a retired generation has left. One comes before the reading and one is part of it.
        let leavings = [".first", ".second"].map { folder.appending(path: $0) }
        disk.before(.delete) {
            try? FileManager.default.createDirectory(at: leavings[1], withIntermediateDirectories: false)
            disk.before(.delete) {
                DispatchQueue.main.sync { MainActor.assumeIsolated { keeper.close() } }
            }
        }
        try FileManager.default.createDirectory(at: leavings[0], withIntermediateDirectories: false)
        await desk.open()
        #expect(!FileManager.default.fileExists(atPath: leavings[1].path), "it closed during the reading")
        #expect(keeper.content == nil)
    }

    /// Catches a second question while the first is on the screen, and one that comes back after "Don't Allow" because
    /// the user had tapped twice.
    @Test func iOSAsksOnlyOnce() async {
        let desk = Desk()
        await desk.appear()
        desk.world.copy("one")
        desk.pasteboard.asks = true
        desk.world.isRefused = true
        await desk.open()
        await desk.pass()
        await desk.pass()
        desk.keeper.close()
        await desk.open()
        #expect(desk.pasteboard.reads == 1)
        desk.pasteboard.answer()
        await desk.settle()
        #expect(desk.pasteboard.reads == 1, "opening again must not ask again")
        #expect(desk.keeper.note == .lastCopy(.refused))

        await desk.keeper.tapNote()
        await desk.keeper.tapNote()
        await desk.settle()
        desk.pasteboard.answer()
        await desk.settle()
        #expect(desk.pasteboard.reads == 2)
        #expect(!desk.pasteboard.isWaiting)
        desk.world.isRefused = false
        await desk.keeper.tapNote()
        await desk.settle()
        desk.pasteboard.answer()
        await desk.settle()
        #expect(desk.cards == ["one"])
    }

    /// Catches an opening that is forgotten because the keyboard has just come on the screen and still looks.
    @Test func anOpeningWaitsForTheLookThatRuns() async {
        let desk = Desk()
        desk.world.copy("one")
        desk.pasteboard.isSlow = true
        await desk.appear()
        await desk.open()
        #expect(desk.pasteboard.looks == 1)
        #expect(desk.cards == [], "the panel does not wait")
        desk.pasteboard.isSlow = false
        desk.pasteboard.answer()
        await desk.settle()
        #expect(desk.pasteboard.looks == 2)
        #expect(desk.cards == ["one"])
    }

    /// Catches a question from iOS that comes out of nowhere, for a panel that has closed.
    @Test(arguments: [true, false])
    func nothingIsReadForAClosedPanel(hasToWait: Bool) async {
        let desk = Desk()
        desk.world.copy("one")
        desk.pasteboard.isSlow = hasToWait
        await desk.appear()
        desk.pasteboard.isSlow = true
        await desk.open()
        desk.keeper.close()
        desk.pasteboard.isSlow = false
        desk.pasteboard.answer()
        await desk.settle()
        #expect(desk.pasteboard.reads == 0)
        await desk.open()
        #expect(desk.cards == ["one"], "it is still a new copy")
    }

    /// Catches the same question if the panel closes in the last moment, while the keyboard notes down what it is
    /// about to read.
    @Test func nothingIsReadForAPanelThatClosesInTheLastMoment() async {
        let desk = await Desk.keeping("one")
        desk.world.copy("two")
        let keeper = desk.keeper
        desk.world.disk.before(.write) {
            DispatchQueue.main.sync { MainActor.assumeIsolated { keeper.close() } }
        }
        await desk.open()
        #expect(keeper.content == nil, "it has closed")
        #expect(desk.pasteboard.reads == 1, "only the first copy")
        await desk.open()
        #expect(keeper.note == .lastCopy(.lastCopy))
        await keeper.tapNote()
        await desk.settle()
        #expect(desk.cards == ["two", "one"])
    }

    /// Catches a look that decides by what the app said before, while the news from the app still waits behind a slow
    /// disk. The app has not come to erasing yet.
    @Test func nothingIsReadAfterTheAppHasSwitchedItOff() async throws {
        let desk = await Desk.keeping("one")
        desk.world.copy("two")
        desk.pasteboard.isSlow = true
        await desk.open()
        #expect(desk.pasteboard.isWaiting)
        // While the keyboard erases what is due, the app switches the history off, and iOS answers.
        let (keeper, pasteboard, world) = (desk.keeper, desk.pasteboard, desk.world)
        let leaving = world.directory.appending(path: ".old")
        try FileManager.default.createDirectory(at: leaving, withIntermediateDirectories: false)
        world.processes.changeClipboard(isOn: false)
        let off = world.published
        world.disk.before(.delete) {
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    keeper.follow(off)
                    pasteboard.answer()
                }
            }
            // Long enough for the look to go on, if nothing holds it.
            Thread.sleep(forTimeInterval: 0.1)
        }
        keeper.appear()
        await desk.settle()
        #expect(!FileManager.default.fileExists(atPath: leaving.path), "the app was faster than the disk")
        #expect(pasteboard.reads == 1, "only the first copy")
        #expect(keeper.content == .off)
    }

    /// Catches a keyboard that looks at what people copy although they never asked for a history.
    @Test(arguments: [false, nil] as [Bool?])
    func withoutAHistoryNobodyLooks(isOn: Bool?) async {
        let desk = Desk(isOn: isOn)
        desk.world.copy("one")
        await desk.appear()
        await desk.open()
        await desk.pass()
        await desk.keeper.tapNote()
        await desk.settle()
        #expect(desk.pasteboard.looks == 0)
        #expect(desk.keeper.content == .off)
    }

    // MARK: While the panel is open

    /// Catches a copy that is read without a tap, and one that the panel never notices.
    @Test func aNewCopyIsOfferedWithinASecond() async {
        let desk = await Desk.keeping("one")
        await desk.open()
        desk.world.copy("two")
        #expect(desk.clock.pause == 1)
        await desk.pass()
        #expect(desk.keeper.note == .lastCopy(.newCopy))
        #expect(desk.pasteboard.reads == 1)
        #expect(desk.cards == ["one"])
        await desk.keeper.tapNote()
        await desk.settle()
        #expect(desk.cards == ["two", "one"])
        #expect(desk.keeper.note == .lifetime)
    }

    /// Catches a note that has gone, or changes back and forth, although nothing happened. And a look that asks iOS for
    /// everything, or touches the disk, each second for as long as the keyboard is there.
    @Test func lookingAgainChangesNothing() async {
        let desk = Desk()
        await desk.appear()
        desk.world.copy("made-up", types: [ClipboardWorld.secretType])
        await desk.open()
        var changes = 0
        desk.keeper.onChange = { changes += 1 }
        desk.world.disk.crash(after: 0)
        for _ in 0..<5 { await desk.pass() }
        #expect(desk.keeper.note == .lastCopy(.secret))
        #expect(changes == 0)
        #expect(desk.pasteboard.glances == 7, "on the screen, on opening, and once a second")
        #expect(desk.pasteboard.looks == 2, "only on the screen and on opening")
        #expect(!desk.world.disk.hasCrashed)
    }

    /// Catches a panel that says "now" about a copy for as long as it is open.
    @Test func theTimesOnTheCardsMoveOn() async {
        let desk = await Desk.keeping()
        await desk.open()
        var changes = 0
        desk.keeper.onChange = { changes += 1 }
        for _ in 0..<61 { await desk.pass() }
        #expect(changes == 1)
    }

    // MARK: By themselves

    /// Catches a look that runs only while the panel is open: of several copies, the panel would have the last one. And
    /// a copy that joins without a sign.
    @Test func copiesJoinWhileTheKeyboardIsOnTheScreen() async {
        let desk = await Desk.readingByItself("one")
        var signs = 0
        desk.keeper.onJoin = { signs += 1 }
        for text in ["two", "three"] {
            #expect(desk.clock.pause == 1)
            desk.world.copy(text)
            await desk.pass()
        }
        #expect(desk.world.textsOnDisk == ["one", "two", "three"])
        #expect(signs == 2)
        #expect(desk.keeper.content == nil, "nothing that was copied stays in memory")
        desk.world.copy("two")
        await desk.pass()
        #expect(signs == 3, "it moves to the front")
        await desk.open()
        #expect(desk.cards == ["two", "three", "one"])
        #expect(desk.pasteboard.reads == 4, "opening finds nothing new")
    }

    /// The same for the last copy from the time without a keyboard.
    @Test func theLastCopyJoinsWhenTheKeyboardAppears() async {
        let desk = await Desk.readingByItself("one")
        desk.keeper.disappear()
        for text in ["two", "three"] { desk.world.copy(text) }
        await desk.pass()
        #expect(desk.pasteboard.reads == 1, "a keyboard that has gone does not look")
        await desk.appear()
        #expect(desk.world.textsOnDisk == ["one", "three"])
    }

    /// Catches a new card that nobody sees until the panel opens again.
    @Test func anOpenPanelShowsWhatJoins() async {
        let desk = await Desk.readingByItself("one")
        await desk.open()
        #expect(!desk.keeper.isOpening)
        desk.world.copy("two")
        await desk.pass()
        #expect(desk.cards == ["two", "one"])
        #expect(desk.keeper.note == .lifetime)
    }

    /// Catches a look in the middle of a dictation, and copies that are forgotten because of one.
    @Test func behindTheListeningSheetNobodyLooks() async {
        let desk = await Desk.readingByItself("one")
        desk.keeper.isCovered = true
        let glances = desk.pasteboard.glances
        desk.world.copy("two")
        await desk.pass()
        await desk.appear()
        #expect(desk.pasteboard.glances == glances)
        desk.keeper.isCovered = false
        await desk.settle()
        #expect(desk.clock.pause == 1)
        await desk.pass()
        #expect(desk.world.textsOnDisk == ["one", "two"])
    }

    /// Catches a sheet that keeps copies longer than promised.
    @Test func behindTheListeningSheetCopiesStillGo() async {
        let desk = await Desk.readingByItself("one")
        desk.keeper.isCovered = true
        await desk.settle()
        await desk.pass(Self.day)
        #expect(desk.world.files.isEmpty)
    }

    /// Catches a copy that is read for a keyboard that has just gone, or for one that is listening by now. And one that
    /// is lost because of that.
    @Test(arguments: [true, false])
    func aLookThatComesTooLateReadsNothing(isKeyboardGone: Bool) async {
        let desk = await Desk.readingByItself("one")
        desk.world.copy("two")
        desk.pasteboard.isSlow = true
        await desk.pass()
        #expect(desk.pasteboard.isWaiting)
        if isKeyboardGone { desk.keeper.disappear() } else { desk.keeper.isCovered = true }
        desk.pasteboard.isSlow = false
        desk.pasteboard.answer()
        await desk.settle()
        #expect(desk.pasteboard.reads == 1)
        if isKeyboardGone {
            await desk.appear()
        } else {
            // Nothing but the look each second comes after the sheet.
            desk.keeper.isCovered = false
            await desk.settle()
        }
        await desk.pass()
        #expect(desk.world.textsOnDisk == ["one", "two"], "it is still a new copy")
    }

    /// Catches a password that joins by itself because the keeper does not say what kind of field is in front, or says
    /// what it was before.
    @Test func inAPrivateFieldACopyIsOnlyOffered() async {
        let desk = await Desk.readingByItself("one")
        desk.world.isFieldPrivate = true
        desk.world.copy("made-up")
        await desk.pass()
        desk.world.isFieldPrivate = false
        await desk.pass()
        #expect(desk.pasteboard.reads == 1)
        await desk.open()
        #expect(desk.keeper.note == .lastCopy(.lastCopy))
        await desk.keeper.tapNote()
        await desk.settle()
        #expect(desk.cards == ["made-up", "one"])
    }

    /// The user has set iOS to ask again. Catches a question for every copy, a second one while the first is on the
    /// screen, and a user who is never told why nothing joins any more.
    @Test func whenIOSAsksAgainItAsksOnlyOnce() async {
        let desk = await Desk.readingByItself("one")
        desk.pasteboard.asks = true
        desk.world.secondsToRead = 2
        desk.world.copy("two")
        for _ in 0..<3 { await desk.pass() }
        #expect(desk.pasteboard.reads == 2)
        desk.pasteboard.answer()
        await desk.settle()
        #expect(desk.world.textsOnDisk == ["one", "two"])
        for text in ["three", "four"] {
            desk.world.copy(text)
            await desk.pass()
        }
        #expect(desk.pasteboard.reads == 2)
        await desk.open()
        desk.pasteboard.answer()
        await desk.settle()
        #expect(desk.cards == ["four", "two", "one"])
        #expect(desk.keeper.note == .lastCopy(.asksEachTime))
    }

    /// Catches "New copy. Add it" that flashes each time the panel opens, although opening adds the copy.
    @Test func openingDoesNotOfferWhatItAdds() async {
        let desk = await Desk.keeping("one")
        desk.world.copy("two")
        await desk.pass()
        #expect(desk.pasteboard.reads == 1, "iOS may ask")
        var notes: Set<String> = []
        desk.keeper.onChange = { [keeper = desk.keeper] in notes.insert("\(keeper.note)") }
        await desk.open()
        #expect(desk.cards == ["two", "one"])
        #expect(notes == ["lifetime"])
    }

    /// Catches a copy that is read although the panel has closed and iOS may ask, and one that no longer joins by itself
    /// because the user has closed the panel quickly.
    @Test func closingInTheLastMomentCostsNothingWhileIOSDoesNotAsk() async {
        let desk = await Desk.readingByItself("one")
        let keeper = desk.keeper
        for text in ["two", "three"] {
            desk.world.copy(text)
            desk.world.disk.before(.write) {
                DispatchQueue.main.sync { MainActor.assumeIsolated { keeper.close() } }
            }
            await desk.open()
            #expect(keeper.content == nil, "it has closed")
        }
        #expect(desk.world.textsOnDisk == ["one", "two", "three"])
    }

    /// The app says that it has copied something only after the keyboard has read that. Catches a look each second that
    /// does not hear it, because nothing new was copied. A foreign copy then makes iOS ask although nobody tapped.
    @Test func aLateWordFromTheAppIsHeardWithoutANewCopy() async {
        let desk = Desk()
        await desk.appear()
        desk.world.copy("one")
        await desk.open()
        await desk.close()
        desk.world.processes.host?.publishOwnCopy(now: desk.world.now)
        await desk.pass()
        let looks = desk.pasteboard.looks
        await desk.pass()
        #expect(desk.pasteboard.looks == looks, "it is heard once")
        // This one takes the place of the first word.
        desk.world.copyInApp("two")
        await desk.pass()
        let reads = desk.pasteboard.reads
        desk.world.copy("three")
        await desk.pass()
        #expect(desk.pasteboard.reads == reads, "nobody knows whether iOS asks")
    }

    /// Seen on an iPhone after the app in front had been ended. Catches a keeper that goes on looking: it would note the
    /// next copy, and the next keyboard would then only offer it.
    @Test func whatIsLeftOfAKeyboardStopsLooking() async {
        let left = await Desk.readingByItself("one")
        let next = Desk(beside: left)
        await next.appear()
        left.pasteboard.isAlone = true
        left.world.copy("two")
        await left.pass()
        #expect(left.clock.pause == nil, "it waits for nothing any more")
        await next.pass()
        #expect(next.world.textsOnDisk == ["one", "two"])
    }

    /// iOS pauses the keyboard in the middle of a look. The user copies a password and clears everything in the app, and
    /// the same keyboard comes back. Catches old facts taken for a look after Clear all: the password would then join.
    @Test func aLookFromBeforeAClearIsDoneAgain() async throws {
        let desk = await Desk.readingByItself("one")
        desk.keeper.disappear()
        desk.pasteboard.afterFacts = {
            desk.world.copy("made-up password")
            #expect(throws: Never.self) { try desk.world.clearInApp() }
            desk.keeper.follow(desk.world.published)
            desk.keeper.appear()
        }
        await desk.appear()
        await desk.pass()
        #expect(desk.world.textsOnDisk == [])
        await desk.open()
        #expect(desk.cards == [])
        #expect(desk.keeper.note == .lastCopy(.lastCopy), "a tap adds it")
    }

    /// The same after a tap on the offer, whose look runs or still waits for another one. Catches a tap that counts for
    /// the copy after it.
    @Test(arguments: [false, true]) func aTapFromBeforeAClearIsNotForTheNextCopy(waits: Bool) async throws {
        let desk = await Desk.keeping("one")
        await desk.open()
        desk.world.copy("two")
        await desk.pass()
        #expect(desk.keeper.note == .lastCopy(.newCopy))
        let reads = desk.pasteboard.reads
        desk.pasteboard.isSlow = true
        if waits {
            desk.keeper.appear()
            await desk.settle()
        }
        await desk.keeper.tapNote()
        await desk.settle()
        #expect(desk.pasteboard.isWaiting)

        desk.world.copy("made-up password")
        try desk.world.clearInApp()
        desk.keeper.follow(desk.world.published)
        desk.pasteboard.isSlow = false
        desk.pasteboard.answer()
        await desk.settle()
        await desk.pass()
        #expect(desk.pasteboard.reads == reads)
        #expect(desk.cards == [])
        #expect(desk.keeper.note == .lastCopy(.lastCopy), "another tap adds it")
    }

    /// The user has chosen a list in the app just before. Catches a panel that never looks for the new copy.
    @Test func aPanelThatOpensDuringNewsFromTheAppStillLooks() async {
        let desk = await Desk.keeping("one")
        desk.world.copy("two")
        desk.pasteboard.afterFacts = {
            #expect(throws: Never.self) { try desk.world.choose(layout: .list) }
            desk.keeper.follow(desk.world.published)
        }
        await desk.open()
        #expect(desk.cards == ["two", "one"])
        #expect(!desk.keeper.isOpening)
    }

    /// The app copies something while the keyboard looks at the copy before that. Catches its word taken for one about
    /// the older copy: the app's own copy would then prove that iOS does not ask.
    @Test func aWordDuringALookIsAboutTheNextCopy() async {
        let desk = Desk()
        await desk.appear()
        desk.pasteboard.afterFacts = { desk.world.copyInApp("one") }
        desk.world.copy("made-up", types: [ClipboardWorld.secretType])
        await desk.pass()
        await desk.open()
        #expect(desk.cards == ["one"])
        await desk.close()
        let reads = desk.pasteboard.reads
        desk.world.copy("two")
        await desk.pass()
        #expect(desk.pasteboard.reads == reads, "nobody knows whether iOS asks")
    }

    /// Catches a password that stays in the history because it could not be deleted at the moment when its app emptied
    /// the clipboard, and a keyboard that goes on asking iOS for everything after that is done.
    @Test func anEmptiedClipboardIsTriedAgainUntilItsCopyIsGone() async throws {
        let desk = await Desk.readingByItself("made-up")
        let file = try #require(desk.world.files.first)
        let folder = desk.world.directory.appending(path: file).deletingLastPathComponent().path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        desk.world.emptyClipboard()
        await desk.pass()
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
        #expect(desk.world.files.count == 1)
        await desk.pass()
        #expect(desk.world.files.isEmpty)
        let looks = desk.pasteboard.looks
        await desk.pass()
        #expect(desk.pasteboard.looks == looks)
    }

    // MARK: Pins, form and time

    /// Catches a pin that is lost with the panel, one that goes with all others, and a number that the card loses.
    @Test func aPinnedCopyIsInFrontAndStays() async throws {
        let desk = await Desk.readingByItself("one")
        desk.world.copy("two")
        await desk.open()
        desk.tap(1)
        let one = try #require(desk.items.last)
        #expect(await desk.keeper.pin(one.id))
        #expect(desk.cards == ["one", "two"])
        #expect(desk.items.map(\.isPinned) == [true, false])
        #expect(desk.keeper.order(of: one.id) == 1)
        #expect(await desk.keeper.eraseAll())
        #expect(desk.cards == ["one"])
        await desk.close()
        await desk.pass(8 * Self.day)
        await desk.open()
        #expect(desk.cards == ["one"])

        #expect(await desk.keeper.pin(one.id, false))
        #expect(desk.items.map(\.isPinned) == [false])
        await desk.pass(Self.day)
        #expect(desk.cards == [], "its time has started again")
    }

    /// Catches a pin that drops another one, or that does nothing without a word. And a word that stays for good.
    @Test func thePinThatIsTooMuchIsExplained() async throws {
        let desk = await Desk.readingByItself("0")
        await desk.open()
        for number in 1...ClipboardClient.maxPinned {
            desk.world.copy("\(number)")
            await desk.pass()
            await desk.keeper.pin(try #require(desk.items.first { !$0.isPinned }).id)
        }
        #expect(desk.keeper.note == .lifetime)
        let last = try #require(desk.items.last)
        #expect(!last.isPinned)
        #expect(await !desk.keeper.pin(last.id))
        #expect(desk.keeper.note == .tooManyPinned)
        await desk.keeper.tapNote()
        #expect(desk.keeper.note == .tooManyPinned, "a tap on it does nothing")
        desk.tap(0)
        #expect(desk.keeper.note == .added(1))
        await desk.keeper.pin(last.id)
        await desk.keeper.pin(desk.items[0].id, false)
        #expect(desk.keeper.note == .added(1), "there is room now")
        #expect(await desk.keeper.pin(last.id))
    }

    /// Catches a card that stays where it is without a word, and a word about a card that has gone.
    @Test func aPinThatFailsIsSaidWhileTheCardIsThere() async throws {
        let desk = await Desk.readingByItself("one")
        await desk.open()
        let one = desk.items[0]
        // Without room, there cannot be a folder for the first pin.
        desk.world.disk.fill()
        #expect(await !desk.keeper.pin(one.id))
        #expect(desk.keeper.note == .notPinned)
        #expect(desk.cards == ["one"])
        desk.world.disk.fill(false)
        // Meanwhile another keyboard has erased it.
        let other = Desk(beside: desk)
        await other.appear()
        await other.open()
        #expect(await other.keeper.eraseAll())
        #expect(await !desk.keeper.pin(one.id))
        #expect(desk.cards == [])
        #expect(desk.keeper.note == .lifetime)
    }

    /// Catches an open panel that goes on in the old form, says the old time, and keeps copies for it.
    @Test func anotherFormAndAnotherTimeCountAtOnce() async throws {
        let desk = await Desk.readingByItself("one")
        await desk.open()
        #expect(desk.keeper.layout == .cards)
        #expect(desk.keeper.lifetime == .day)
        var changes = 0
        desk.keeper.onChange = { changes += 1 }
        try desk.world.choose(layout: .list, lifetime: .hour)
        desk.keeper.follow(desk.world.published)
        await desk.settle()
        #expect(changes > 0)
        #expect(desk.keeper.layout == .list)
        #expect(desk.keeper.lifetime == .hour)
        #expect(desk.cards == ["one"])
        await desk.pass(60 * 60)
        #expect(desk.cards == [])
    }

    // MARK: The note

    /// Catches "2 added" in the place of something that waits for a tap, and a reason that nobody sees because a card
    /// was tapped before.
    @Test func whatTheNoteSays() async throws {
        let desk = await Desk.keeping("one")
        desk.world.copyInApp("two")
        await desk.open()
        #expect(desk.keeper.note == .lifetime)
        desk.tap(0)
        desk.tap(1)
        #expect(desk.keeper.note == .added(2))

        desk.world.copy("made-up", types: [ClipboardWorld.secretType])
        await desk.pass()
        #expect(desk.keeper.note == .lastCopy(.secret), "it is newer than the taps")
        desk.tap(0)
        #expect(desk.keeper.note == .added(3), "it was read by now")
        desk.world.copy("made-up too", types: [ClipboardWorld.secretType])
        await desk.pass()
        #expect(desk.keeper.note == .lastCopy(.secret), "this is about another copy")
        desk.tap(0)
        #expect(desk.keeper.note == .added(4))
        guard case .items(let items) = desk.keeper.content else { throw TestDisk.Crash() }
        await desk.keeper.erase(items[1].id)
        await desk.pass()
        #expect(desk.keeper.note == .added(4), "erasing a card is no news about the last copy")

        desk.world.copy("three")
        await desk.pass()
        desk.tap(0)
        #expect(desk.keeper.note == .lastCopy(.newCopy), "it is still to do")
        desk.keeper.close()
        await desk.open()
        #expect(desk.keeper.note == .lifetime, "a new panel counts from the start")
    }

    /// Catches numbers that do not say what went in last, and numbers that are left from the last time.
    @Test func theCardsKnowTheirOrder() async throws {
        let desk = await Desk.keeping("one")
        desk.world.copy("two")
        await desk.open()
        guard case .items(let items) = desk.keeper.content else { throw TestDisk.Crash() }
        for index in [0, 1, 0] { desk.tap(index) }
        #expect(items.map { desk.keeper.order(of: $0.id) } == [3, 2])
        #expect(items.map { desk.keeper.item($0.id)?.text } == ["two", "one"])
        desk.keeper.close()
        #expect(desk.keeper.item(items[0].id) == nil, "nothing stays in memory")
        await desk.open()
        #expect(items.map { desk.keeper.order(of: $0.id) } == [nil, nil])
    }

    // MARK: Pictures

    /// Catches a tap that does nothing for the eye, a second step that nobody is told about, and a ring or a note that
    /// stays when Paste would bring something else.
    @Test func aTappedPictureWaitsForPaste() async throws {
        let desk = await Desk.readingByItself("one")
        desk.world.copyPicture("a photo")
        await desk.open()
        #expect(desk.cards == ["a picture", "one"])
        let (picture, one) = (desk.items[0], desk.items[1])
        #expect(await desk.keeper.smallPicture(of: picture.id) == Data("small a photo".utf8))
        let reads = desk.pasteboard.reads

        #expect(await desk.keeper.makeReady(picture.id))
        #expect(desk.world.copy?.picture == "a photo")
        #expect(desk.world.copy?.types == ["public.heic", PasteboardFacts.ownMark])
        await desk.settle()
        await desk.pass()
        #expect(desk.keeper.note == .pictureReady)
        #expect(desk.keeper.isReady(picture.id))
        #expect(desk.keeper.order(of: picture.id) == nil, "it is not in the text yet")
        #expect(desk.pasteboard.reads == reads, "its own picture is no new copy")
        #expect(desk.cards == ["a picture", "one"])

        desk.keeper.add(one.id)
        #expect(desk.keeper.note == .added(1))
        #expect(desk.keeper.isReady(picture.id), "Paste still brings it")
        desk.world.copy("two")
        await desk.pass()
        #expect(!desk.keeper.isReady(picture.id))
        #expect(desk.cards == ["two", "a picture", "one"])

        #expect(await desk.keeper.makeReady(picture.id))
        await desk.close()
        await desk.open()
        #expect(!desk.keeper.isReady(picture.id), "a new panel begins anew")
        #expect(desk.keeper.note == .lifetime)
    }

    /// The tap replaces a copy that was only offered. Catches "New copy. Add it" for a copy that is gone, and in the place
    /// of the words that the user needs now.
    @Test func aTappedPictureEndsAnOffer() async throws {
        let desk = Desk()
        await desk.appear()
        // iOS has asked, so the keyboard only offers the next copy.
        desk.world.secondsToRead = 2
        desk.world.copyPicture("a photo")
        await desk.open()
        desk.world.copy("two")
        await desk.pass()
        #expect(desk.keeper.note == .lastCopy(.newCopy))
        #expect(await desk.keeper.makeReady(desk.items[0].id))
        #expect(desk.keeper.note == .pictureReady)
        await desk.settle()
        desk.keeper.add(desk.items[0].id)
        #expect(desk.keeper.note == .added(1), "nothing is left to offer")
    }

    /// Another keyboard has erased it, or the iPhone was locked. Catches a clipboard that is emptied for nothing, and a
    /// tap that fails without a word.
    @Test func aPictureThatCannotBeReadChangesNothing() async throws {
        let desk = await Desk.readingByItself("one")
        desk.world.copyPicture("a photo")
        await desk.open()
        let id = desk.items[0].id
        let folder = desk.world.directory.appending(
            path: try #require(desk.world.files.first { $0.hasSuffix(".image") }))
        let original = folder.appending(path: "original.public.heic").path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: original)
        let change = desk.world.change
        #expect(await !desk.keeper.makeReady(id))
        #expect(desk.keeper.note == .pictureNotReady)
        desk.keeper.add(desk.items[1].id)
        #expect(desk.keeper.note == .added(1))
        try FileManager.default.removeItem(at: folder)
        #expect(await !desk.keeper.makeReady(id))
        #expect(desk.keeper.note == .added(1), "the card has gone, so there is nothing to say about it")
        #expect(desk.cards == ["one"])
        #expect(desk.world.change == change)
    }

    /// The keyboard has asked iOS what is there, and the user taps before the answer. Catches a ring and a note that go
    /// because of a copy from before the tap.
    @Test func aLookFromBeforeTheTapChangesNothing() async throws {
        let desk = await Desk.readingByItself("one")
        desk.world.copyPicture("a photo")
        await desk.open()
        let picture = desk.items[0].id
        desk.world.copy("two")
        desk.pasteboard.isLate = true
        await desk.pass()
        #expect(desk.pasteboard.isWaiting)
        #expect(await desk.keeper.makeReady(picture))
        desk.pasteboard.answer()
        await desk.settle()
        #expect(desk.keeper.isReady(picture))
        #expect(desk.keeper.note == .pictureReady)
        #expect(desk.world.copy?.picture == "a photo")
    }

    // MARK: Erasing

    /// Catches a promise that is kept only when the user opens the clipboard.
    @Test(arguments: [true, false])
    func aCopyGoesWhenItIsDue(isOpen: Bool) async {
        let desk = await Desk.keeping()
        if isOpen { await desk.open() }
        await desk.pass(Self.day - 1)
        #expect(desk.world.textsOnDisk == ["one"])
        #expect(desk.clock.pause == 1)
        await desk.pass()
        #expect(desk.world.files.isEmpty)
        #expect(desk.cards == (isOpen ? [] : nil))
    }

    @Test func aCopyGoesWhenTheKeyboardComesBack() async {
        let desk = await Desk.keeping()
        desk.keeper.disappear()
        await desk.pass(Self.day)
        #expect(desk.world.files.count == 1, "a keyboard that has gone does nothing")
        await desk.appear()
        #expect(desk.world.files.isEmpty)
    }

    /// Catches a copy that stays for good because the app has not said anything, as before the first unlock, or has
    /// switched the history off while the folder could not be erased. And one that goes after a day although the user
    /// has perhaps chosen a week, which such a keyboard cannot know.
    @Test func dueCopiesGoWithoutAWordFromTheApp() async {
        let desk = await Desk.keeping()
        let next = Desk(beside: desk)
        desk.world.now += Self.day
        next.keeper.appear()
        await next.settle()
        #expect(desk.world.files.count == 1)
        await next.pass(6 * Self.day)
        #expect(desk.world.files.isEmpty)
    }

    /// Catches a wait of hours that a changed clock makes wrong. The copy is due a day later by the new clock.
    @Test func aChangedClockIsNoticedWithinAMinute() async throws {
        let desk = await Desk.keeping()
        #expect(try #require(desk.clock.pause) <= 60)
        desk.world.now += Self.day
        await desk.pass(0)
        #expect(desk.world.files.isEmpty)

        // Set back, the copy is from the future, and nobody can say how old it is.
        desk.world.copy("two")
        await desk.open()
        #expect(desk.cards == ["two"])
        desk.world.now -= Self.day
        await desk.pass(0)
        #expect(desk.world.files.isEmpty)
        #expect(desk.cards == [])
    }

    /// Catches a copy that comes back after Clear all, or after the history was switched off, because iOS was still
    /// asking.
    @Test(arguments: [true, false])
    func nothingComesBackAfterErasing(isSwitchedOff: Bool) async throws {
        let desk = await Desk.keeping("one")
        desk.world.copy("two")
        desk.pasteboard.asks = true
        await desk.open()
        if isSwitchedOff {
            try desk.world.change(isOn: false)
            desk.keeper.follow(desk.world.published)
        } else {
            #expect(await desk.keeper.eraseAll())
        }
        desk.pasteboard.answer()
        await desk.settle()
        #expect(desk.world.files.isEmpty)
        #expect(desk.keeper.content == (isSwitchedOff ? .off : .items([])))
    }

    /// Catches a panel that looks empty while the copies are still on the disk.
    @Test func whatCouldNotBeErasedIsSaidAndTriedAgain() async throws {
        let desk = await Desk.keeping("one")
        desk.world.copy("two")
        await desk.open()
        let file = try #require(desk.world.files.first)
        let folder = desk.world.directory.appending(path: file).deletingLastPathComponent().path
        func lock(_ isLocked: Bool) throws {
            try FileManager.default.setAttributes(
                [.posixPermissions: isLocked ? 0o500 : 0o700], ofItemAtPath: folder)
        }
        try lock(true)
        #expect(await !desk.keeper.eraseAll())
        desk.tap(0)
        #expect(desk.keeper.note == .notErased)
        #expect(await !desk.keeper.makeReady(desk.items[1].id), "it is no picture")
        #expect(desk.keeper.note == .notErased, "a tap that fails must not hide that")
        #expect(desk.cards == ["two", "one"])
        try lock(false)
        await desk.keeper.tapNote()
        #expect(desk.keeper.note != .notErased)
        #expect(desk.cards == [])
        #expect(desk.world.files.isEmpty)
    }

    @Test func oneCopyCanGoAlone() async throws {
        let desk = await Desk.keeping("one")
        desk.world.copy("two")
        await desk.open()
        guard case .items(let items) = desk.keeper.content else { throw TestDisk.Crash() }
        #expect(await desk.keeper.erase(items[0].id))
        #expect(desk.cards == ["one"])
        #expect(desk.world.textsOnDisk == ["one"])
        await desk.pass()
        #expect(desk.keeper.note == .lifetime, "the erased copy is not offered again")
    }

    // MARK: When things go wrong

    /// Catches a copy that a full iPhone loses for good.
    @Test func withRoomAgainATapKeepsTheCopy() async {
        let desk = await Desk.keeping("one")
        desk.world.copy("two")
        desk.world.disk.fill()
        await desk.open()
        #expect(desk.keeper.note == .lastCopy(.notKept))
        #expect(desk.cards == ["one"])
        #expect(desk.pasteboard.reads == 1, "a read that nobody could remember")
        desk.world.disk.fill(false)
        await desk.keeper.tapNote()
        await desk.settle()
        #expect(desk.cards == ["two", "one"])
    }

    /// Catches a locked iPhone that looks like an empty history.
    @Test func aLockedPhoneIsNotAnEmptyHistory() async throws {
        let desk = await Desk.keeping()
        let file = desk.world.directory.appending(path: try #require(desk.world.files.first)).path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file)
        await desk.open()
        #expect(desk.keeper.content == .unreadable)
        desk.keeper.close()
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file)
        await desk.open()
        #expect(desk.cards == ["one"])
    }

    /// iOS can end the keyboard while it asks. Catches a new one that asks again at once, and an answer to the
    /// old one that brings the copy in twice.
    @Test func aKeyboardThatEndsDuringTheQuestion() async {
        let desk = Desk()
        await desk.appear()
        desk.world.copy("one")
        desk.pasteboard.asks = true
        await desk.open()
        let next = Desk(beside: desk)
        await next.appear()
        await next.open()
        #expect(next.pasteboard.reads == 0)
        #expect(next.keeper.note == .lastCopy(.lastCopy))
        await next.keeper.tapNote()
        await next.settle()
        #expect(next.cards == ["one"])
        desk.pasteboard.answer()
        await desk.settle()
        #expect(desk.world.textsOnDisk == ["one"])
    }

    /// Catches a panel that goes on showing what another keyboard has erased.
    @Test func twoKeyboardsAtOnce() async {
        let desk = await Desk.keeping()
        let other = Desk(beside: desk)
        await other.appear()
        await other.open()
        #expect(other.cards == ["one"])
        await desk.open()
        await desk.keeper.eraseAll()
        await other.pass(60)
        #expect(other.cards == [])
        #expect(other.pasteboard.reads == 0)
    }

    /// Catches two cards for one copy that two keyboards have found by themselves in the same second, and a keyboard that
    /// asks the user to add what the other one has added.
    @Test func twoKeyboardsThatFindTheSameCopyAddItOnce() async {
        let first = await Desk.readingByItself("one")
        let second = Desk(beside: first)
        await second.appear()
        first.world.copy("two")
        first.world.now += 1
        first.clock.ring()
        second.clock.ring()
        for desk in [first, second] { await desk.settle() }
        #expect(first.world.textsOnDisk.sorted() == ["one", "two"])
        for desk in [first, second] {
            await desk.open()
            #expect(desk.cards == ["two", "one"])
            #expect(desk.keeper.note == .lifetime)
        }
    }
}

/// What a card says about a copy.
@Suite struct ClipboardCardTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func card(_ text: String, seconds: TimeInterval = 0, isPinned: Bool = false) -> ClipboardCard {
        ClipboardCard(
            ClipboardItem(
                id: "a", content: .text(text), addedAt: now.addingTimeInterval(-seconds), isPinned: isPinned),
            now: now)
    }

    /// Catches a card that looks empty because the text starts with blank lines, or shows only the indent of code.
    @Test func theCardStartsWithTheFirstWord() {
        #expect(card("  \n\n\tone  \n\n  two\n").preview == "one\ntwo")
        #expect(card(String(repeating: " ", count: 5_000) + "one").preview == "one")
        #expect(card(String(repeating: "a", count: 30_000)).preview.count == 200)
    }

    /// Catches a card on which every link looks the same, and text that loses its beginning.
    @Test func aLinkShowsWhereItLeads() {
        let link = "https" + "://example.org/notes?a=b://c"
        #expect(card(link).isLink)
        #expect(card(link).preview == "example.org/notes?a=b://c")
        #expect(card("see " + link).preview == "see " + link)
        #expect(!card("see " + link).isLink)
    }

    @Test func onlyLongCopiesCountTheirWords() {
        func words(_ count: Int) -> String { Array(repeating: "word", count: count).joined(separator: " \n") }
        #expect(card(words(18)).words == nil)
        #expect(card(words(19)).words == 19)
        #expect(card(words(19) + "\n").words == 19)
    }

    /// Catches a time that is rounded up, so that a copy seems older than it is, and a clock that was set back.
    @Test(
        arguments: [
            (-90, .justNow), (0, .justNow), (59, .justNow), (60, .minutes(1)), (3_599, .minutes(59)),
            (3_600, .hours(1)), (86_399, .hours(23)), (86_400, .days(1)), (604_799, .days(6)),
        ] as [(TimeInterval, ClipboardCard.Age)])
    func theAge(seconds: TimeInterval, expected: ClipboardCard.Age) {
        #expect(card("one", seconds: seconds).age == expected)
        #expect(!card("one", seconds: seconds).isPinned)
    }

    /// Catches a picture that counts as an empty text, for example as a link or with a number of words.
    @Test func aPictureHasOnlyAnAge() {
        let item = ClipboardItem(id: "a", content: .picture, addedAt: now - 90, isPinned: false)
        let card = ClipboardCard(item, now: now)
        #expect(card.isPicture)
        #expect(card.age == .minutes(1))
        #expect(card.preview.isEmpty)
        #expect(!card.isLink)
        #expect(card.words == nil)
        #expect(!self.card("one").isPicture)
    }

    /// Catches a pinned card that says how old it is, as if it would leave soon.
    @Test func aPinnedCardHasNoAge() {
        #expect(card("one", seconds: 90, isPinned: true).age == nil)
        #expect(card("one", seconds: 90, isPinned: true).isPinned)
    }
}
