import Foundation
import Testing

@testable import EzraIPC

/// What the app does with the clipboard history: the user's switch, Clear all, and each visit.
@Suite struct ClipboardHostTests {
    private let day: TimeInterval = 24 * 60 * 60

    /// The history is on, and holds one copy.
    private func worldWithACopy() async -> ClipboardWorld {
        let world = await ClipboardWorld.on()
        world.copy("one")
        await world.look(.opened)
        return world
    }

    /// Everything in the folder of the history, empty folders and hidden ones too.
    private func names(in world: ClipboardWorld) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: world.directory.path)) ?? []
    }

    // MARK: The normal way

    /// Catches text that is still there after "off", and a history that does not begin again.
    @Test func onOffAndOnAgain() async throws {
        let world = ClipboardWorld()
        #expect(try world.change(isOn: true))
        await world.followApp()
        world.copy("one")
        await world.look(.opened)
        #expect(await world.cards() == ["one"])

        #expect(try world.change(isOn: false))
        #expect(names(in: world).isEmpty)
        await world.followApp()
        #expect(await world.keyboard.content(now: world.now) == .off)
        #expect(await !world.look(.asked))

        #expect(try world.change(isOn: true))
        await world.followApp()
        #expect(await world.cards() == [])
        world.copy("two")
        await world.look(.opened)
        #expect(await world.cards() == ["two"])
    }

    /// The keyboard follows at once and keeps the next copy before the app has erased the old history. Catches a
    /// Clear all that takes the new history too: its folder is made only once, so the history would stay off.
    @Test func clearAllSparesWhatBeginsMeanwhile() async throws {
        let world = await worldWithACopy()
        let processes = world.processes
        let isDone = try ClipboardHost(directory: world.directory).change(
            isOn: true, after: world.published, now: world.now, save: { processes.options.clipboard = $0 },
            publish: {
                let isPublished = processes.publishOptions()
                let new = try #require(world.published).generation
                try world.store.make(new)
                try world.store.save("two", as: ClipboardName(time: world.now), in: new, now: world.now)
                return isPublished
            })
        #expect(isDone)
        #expect(world.textsOnDisk == ["two"])
        await world.followApp()
        #expect(await world.cards() == ["two"])
    }

    /// The keyboard has not heard of it, and saves one more copy while the app erases. Catches a copy that stays.
    @Test func aCopyThatIsSavedMeanwhileIsErasedToo() async throws {
        let world = await worldWithACopy()
        let old = try #require(world.published?.generation)
        let disk = TestDisk()
        let (store, now) = (world.store, world.now)
        disk.before(.move) { _ = try? store.save("two", as: ClipboardName(time: now), in: old, now: now) }
        #expect(try world.change(isOn: false, disk))
        #expect(names(in: world).isEmpty)
        #expect(throws: (any Error).self) {
            try store.save("three", as: ClipboardName(time: now), in: old, now: now)
        }
    }

    /// Catches a folder of a later build that outlives "off", because this build does not know its name.
    @Test func offErasesWhatALaterBuildHasLeft() async throws {
        let world = await worldWithACopy()
        let folder = world.directory.appending(path: "from-a-later-build/words")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("one".utf8).write(to: folder.appending(path: "copy.v9"))
        #expect(try world.change(isOn: false))
        #expect(names(in: world).isEmpty)
    }

    /// Catches a new history that counts as older than the last one. The keyboard would never begin it, and the
    /// switch in the app would show "on".
    @Test func theSwitchWorksAfterTheClockWasSetBack() async throws {
        let world = await worldWithACopy()
        world.now -= 30 * day
        #expect(try world.change(isOn: false))
        #expect(names(in: world).isEmpty)
        #expect(try world.change(isOn: true))
        await world.followApp()
        world.copy("two")
        #expect(await world.look(.opened))
        #expect(await world.cards() == ["two"])
    }

    // MARK: Another form, or another time

    /// Catches a choice that clears the history, one that is forgotten with the next "off", and a shorter time that
    /// waits for the keyboard.
    @Test func anotherFormOrTimeKeepsTheHistory() async throws {
        let world = await worldWithACopy()
        world.now += 2 * 3600
        world.copy("two")
        await world.look(.opened)
        #expect(try world.choose(layout: .list))
        #expect(world.textsOnDisk.count == 2)
        #expect(try world.choose(lifetime: .week))
        #expect(world.textsOnDisk.count == 2)
        #expect(try world.choose(lifetime: .hour))
        #expect(world.textsOnDisk == ["two"], "the app has erased it, and no keyboard was there")
        await world.followApp()
        #expect(await world.cards() == ["two"])

        #expect(try world.change(isOn: false))
        #expect(try world.change(isOn: true))
        #expect(world.published?.layout == .list)
        #expect(world.published?.lifetime == .hour)
    }

    /// iOS ends the app before each step, or the settings lose the last choice. Catches 24 hours that come back after
    /// the user has chosen one: his copies would stay longer than the page has said.
    @Test func aShorterTimeSurvivesACrashAndLostSettings() async throws {
        for crash in ClipboardWorld.AppCrash.allCases {
            let world = await worldWithACopy()
            world.now += 2 * 3600
            #expect(throws: TestDisk.Crash.self) { try world.choose(lifetime: .hour, dying: crash) }
            #expect(try world.reopenApp())
            let isLost = crash == .beforeSaving
            #expect(world.published?.lifetime == (isLost ? .day : .hour), "\(crash)")
            #expect(world.files.isEmpty == !isLost, "\(crash)")
        }
        for isEverythingLost in [false, true] {
            let world = await worldWithACopy()
            let old = world.processes.options.clipboard
            #expect(try world.choose(lifetime: .hour))
            #expect(try world.choose(layout: .list))
            let choice = world.processes.options.clipboard
            world.processes.options.clipboard = isEverythingLost ? nil : old
            #expect(try world.reopenApp())
            #expect(world.processes.options.clipboard == choice, "the page shows it")
            #expect(world.published == choice)
        }
    }

    /// A full iPhone: the choice is in the settings and not in the status. Catches a visit that takes it back, because
    /// the status has the same generation.
    @Test func aTimeThatCouldNotBePublishedIsPublishedLater() async throws {
        let world = await worldWithACopy()
        #expect(try !world.withoutStatus { try world.choose(lifetime: .hour) }, "the page has to say so")
        #expect(world.published?.lifetime == .day)
        world.now += 3600
        await world.keyboard.sweep(now: world.now)
        #expect(world.textsOnDisk == ["one"], "the keyboard cannot know yet")
        #expect(try world.reopenApp())
        #expect(world.published?.lifetime == .hour)
        #expect(world.files.isEmpty)
    }

    // MARK: A step fails

    /// A full iPhone: the keyboard cannot be told. Catches "erased" on the page although the keyboard does not know,
    /// text that stays because one step has failed, and a choice that is forgotten.
    @Test(arguments: [false, true])
    func aStatusThatCannotBeWrittenDoesNotStopTheRest(isOn: Bool) async throws {
        let world = await worldWithACopy()
        let old = world.published
        let isDone = try world.withoutStatus { try world.change(isOn: isOn) }
        #expect(!isDone)
        #expect(world.files.isEmpty)
        #expect(world.published == old)
        #expect(try !world.withoutStatus { try world.visitApp() }, "still not")

        #expect(try world.visitApp())
        #expect(world.published?.isOn == isOn)
        #expect(world.published != old)
        await world.followApp()
        #expect(await world.keyboard.content(now: world.now) == (isOn ? .items([]) : .off))
    }

    /// Catches "erased" on the page while the text is still on the iPhone.
    @Test func textThatCannotBeErasedIsReported() async throws {
        let world = await worldWithACopy()
        let generation = try #require(world.published?.generation)
        let folder = world.directory.appending(path: "\(generation.name)/recent").path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        #expect(try !world.change(isOn: false))
        #expect(world.published?.isOn == false, "the keyboard knows")
        #expect(!world.files.isEmpty)
        #expect(try !world.visitApp(), "still there")

        let hidden = try #require(names(in: world).first)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o700],
            ofItemAtPath: world.directory.appending(path: "\(hidden)/recent").path)
        #expect(try world.visitApp())
        #expect(names(in: world).isEmpty)
    }

    /// The page has promised that a shorter time erases what is older. Catches "done" while it is still there.
    @Test func anOldCopyThatCannotBeErasedIsReported() async throws {
        let world = await worldWithACopy()
        world.now += 2 * 3600
        let generation = try #require(world.published?.generation)
        let folder = world.directory.appending(path: "\(generation.name)/recent").path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        #expect(try !world.choose(lifetime: .hour))
        #expect(world.textsOnDisk == ["one"])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
        #expect(try world.visitApp())
        #expect(world.files.isEmpty)
    }

    // MARK: The app ends in the middle

    /// iOS ends the app before each single step of switching off and of Clear all. Until the user opens it again, the
    /// keyboard has the old history or knows the new choice. After that, the choice counts and nothing is left.
    ///
    /// Catches a choice that is saved too late and so taken back, and a history that is erased before the keyboard
    /// hears why.
    @Test(arguments: [false, true])
    func aCrashAtEachStepIsRepairedByTheNextVisit(isOn: Bool) async throws {
        for crash in ClipboardWorld.AppCrash.allCases {
            let world = await worldWithACopy()
            #expect(throws: TestDisk.Crash.self) { try world.change(isOn: isOn, dying: crash) }
            if crash != .afterPublishing {
                await world.restartKeyboard()
                #expect(await world.cards() == ["one"], "\(crash)")
            }
            #expect(try world.reopenApp())
            let isLost = crash == .beforeSaving
            #expect(world.published?.isOn == (isLost || isOn), "\(crash)")
            #expect(world.files.isEmpty == !isLost, "\(crash)")
            await world.followApp()
            let expected = isLost ? ["one"] : isOn ? [] : nil
            #expect(await world.cards() == expected, "\(crash)")
        }
        for changes in 0..<2 {
            let world = await worldWithACopy()
            let disk = TestDisk()
            disk.crash(after: changes)
            #expect(try !world.change(isOn: isOn, disk), "it must not say that it is done")
            #expect(disk.hasCrashed)
            #expect(try world.reopenApp())
            #expect(names(in: world).isEmpty, "step \(changes)")
            await world.followApp()
            #expect(await world.cards() == (isOn ? [] : nil), "step \(changes)")
        }
    }

    /// The app has died after it told the keyboard, and nobody opens it again. Catches an old history that waits for
    /// the app.
    @Test func theKeyboardFinishesWithoutTheApp() async throws {
        let world = await worldWithACopy()
        #expect(throws: TestDisk.Crash.self) { try world.change(isOn: false, dying: .afterPublishing) }
        world.processes.killHost()
        #expect(world.textsOnDisk == ["one"])
        await world.restartKeyboard()
        #expect(names(in: world).isEmpty)
        #expect(await world.keyboard.content(now: world.now) == .off)
    }

    /// The iPhone went off before iOS had written the app's settings to the disk, or they are lost altogether.
    /// Catches an "off" that the next start of the app takes back, and a switch that shows "off" while the keyboard
    /// keeps copies.
    @Test(arguments: [false, true], [false, true])
    func aChoiceThatTheSettingsHaveLostCounts(isOn: Bool, isEverythingLost: Bool) async throws {
        let world = await worldWithACopy()
        let old = world.processes.options.clipboard
        #expect(try world.change(isOn: isOn))
        let choice = world.processes.options.clipboard
        world.processes.options.clipboard = isEverythingLost ? nil : old
        #expect(try world.reopenApp())
        #expect(world.processes.options.clipboard == choice, "the page shows it")
        #expect(world.published == choice)
        await world.followApp()
        #expect(await world.keyboard.content(now: world.now) == (isOn ? .items([]) : .off))
    }

    /// The settings are lost, and `status.json` does not hold the choice either, because it could not be written then
    /// or cannot be read now. Nobody knows the choice any more, so the switch shows the older "on".
    ///
    /// Catches a keyboard that collects copies again after the user has switched the history off, and a switch that
    /// cannot repair this.
    @Test(arguments: [false, true], [false, true])
    func aChoiceThatIsLostEverywhereKeepsNothing(isOn: Bool, isWritten: Bool) async throws {
        let world = await worldWithACopy()
        let old = world.processes.options.clipboard
        if isWritten {
            #expect(try world.change(isOn: isOn))
            await world.followApp()
            // The app starts before the first unlock since the restart, and the user opens it after that.
            let status = world.processes.directory.appending(path: "ipc/status.json").path
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: status)
            world.processes.startHost()
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: status)
        } else {
            #expect(try !world.withoutStatus { try world.change(isOn: isOn) })
            world.processes.startHost()
        }
        world.processes.options.clipboard = old
        #expect(try world.visitApp())
        #expect(world.processes.options.clipboard == old, "the page shows it")
        #expect(world.published == old)

        await world.restartKeyboard()
        #expect(await world.keyboard.content(now: world.now) == .off)
        world.copy("two")
        #expect(await !world.look(.opened))
        #expect(world.files.isEmpty)

        #expect(try world.change(isOn: false))
        #expect(try world.change(isOn: true))
        await world.followApp()
        world.copy("three")
        await world.look(.opened)
        #expect(await world.cards() == ["three"])
    }

    // MARK: Nothing to follow

    /// Nobody has chosen, or iOS could not read anything yet because the iPhone was not unlocked since its restart.
    /// Catches a visit that erases copies because of that, makes up a choice, or leaves what is over its time.
    @Test func withoutAChoiceOnlyWhatIsOverItsTimeGoes() async throws {
        let world = await worldWithACopy()
        try world.choose(lifetime: .week)
        await world.followApp()
        world.now += 7 * day - 60
        world.copy("two")
        await world.look(.opened)
        world.now += 30
        let files = world.files
        // As a first start leaves it: no choice in the settings, and none in a status.
        world.processes.options.clipboard = nil
        try FileManager.default.removeItem(at: world.processes.directory.appending(path: "ipc/status.json"))
        #expect(files.count == 2)
        #expect(try world.reopenApp())
        #expect(world.files == files, "the user may have chosen 7 days, and nobody knows")
        world.now += 30
        #expect(try world.visitApp())
        #expect(world.textsOnDisk == ["two"])
        #expect(world.processes.options.clipboard == nil)
        #expect(world.published == nil)
        #expect(try world.withoutStatus { try world.visitApp() }, "there is nothing that could be unfinished")
    }

    /// Catches a visit that starts a new history or takes away the current one. The app comes to the screen many
    /// times a day.
    @Test func aVisitKeepsTheHistoryThatIsOn() async throws {
        let world = await worldWithACopy()
        let choice = world.published
        for _ in 0..<3 { #expect(try world.visitApp()) }
        #expect(try world.reopenApp())
        #expect(world.published == choice)
        #expect(await world.cards() == ["one"])
        world.now += day
        #expect(try world.visitApp())
        #expect(world.files.isEmpty, "24 hours, although the keyboard never came")
    }
}
