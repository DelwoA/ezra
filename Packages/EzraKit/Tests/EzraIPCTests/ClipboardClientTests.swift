import Foundation
import Testing

@testable import EzraIPC

private typealias Occasion = ClipboardClient.Occasion

/// When iOS's clipboard is read, and what becomes of it.
@Suite struct ClipboardClientTests {
    private let day: TimeInterval = 24 * 60 * 60

    /// iOS does not ask, and the keyboard knows since it has read "first" when the user opened the clipboard.
    private func worldThatReadsByItself() async -> ClipboardWorld {
        let world = await ClipboardWorld.on()
        world.copy("first")
        await world.look(.opened)
        return world
    }

    /// Whether the keyboard adds the next copy without the user.
    private func readsByItself(_ world: ClipboardWorld) async -> Bool {
        world.secondsToRead = 0.01
        world.isRefused = false
        world.isFieldPrivate = false
        world.copy("next")
        return await world.look(.watched)
    }

    // MARK: The normal way

    @Test func openingAddsTheLastCopyOnce() async {
        let world = await ClipboardWorld.on()
        world.copy("one")
        #expect(await world.look(.opened))
        #expect(await world.cards() == ["one"])
        #expect(await world.keyboard.note == nil)
        for occasion in Occasion.allCases { #expect(await !world.look(occasion)) }
        world.copy("two")
        #expect(await world.look(.opened))
        #expect(await world.cards() == ["two", "one"])
        #expect(world.reads == 2)
    }

    /// While iOS asks each time. Catches a question from iOS without a tap of the user.
    @Test(arguments: [Occasion.appeared, .watched])
    fileprivate func aLookDoesNotMakeIOSAsk(occasion: Occasion) async {
        let world = await ClipboardWorld.on()
        world.secondsToRead = 2
        world.copy("one")
        #expect(await !world.look(occasion))
        #expect(await world.keyboard.note == (occasion == .watched ? .newCopy : nil))
        #expect(await world.look(.opened), "a look must not count as a read")
        world.copy("two")
        #expect(await !world.look(occasion))
        #expect(await world.look(.asked), "the note is a button")
        #expect(await world.cards() == ["two", "one"])
    }

    /// The whole table of section 5.7 in ARCHITECTURE_AND_PLAN.md. Catches a copy that is read twice, or never.
    @Test(arguments: Occasion.allCases)
    fileprivate func eachKindOfCopyAtEachOccasion(occasion: Occasion) async {
        func world(_ prepare: (ClipboardWorld) async -> Void) async -> ClipboardWorld {
            let world = await ClipboardWorld.on()
            world.copy("one")
            await prepare(world)
            return world
        }
        let new = await world { _ in }
        #expect(await new.look(occasion) == [.opened, .asked].contains(occasion))

        let unfinished = await world {
            $0.isRefused = true
            await $0.look(.opened)
            $0.isRefused = false
        }
        #expect(await unfinished.look(occasion) == (occasion == .asked))
        #expect(await unfinished.keyboard.note == (occasion == .asked ? nil : .refused))

        let finished = await world { await $0.look(.opened) }
        #expect(await !finished.look(occasion))
        #expect(await finished.keyboard.note == nil, "there is nothing to offer")

        let old = await world {
            await $0.look(.opened)
            _ = await $0.keyboard.eraseAll()
            await $0.restartPhone()
        }
        #expect(await old.look(occasion) == (occasion == .asked))
        #expect(await old.keyboard.note == (occasion == .asked ? nil : .lastCopy))
        #expect(await old.cards() == (occasion == .asked ? ["one"] : []))
    }

    /// Catches a message that is gone when the user opens the clipboard, because the keyboard saw the copy when it
    /// came on the screen.
    @Test func theReasonIsStillThereOnOpening() async {
        let world = await ClipboardWorld.on()
        world.copy("hidden", types: [ClipboardWorld.secretType])
        await world.look(.appeared)
        await world.look(.opened)
        #expect(await world.keyboard.note == .secret)
        await world.restartKeyboard()
        await world.look(.opened)
        #expect(await world.keyboard.note == .secret)
        world.copy("one")
        await world.look(.opened)
        #expect(await world.keyboard.note == nil)
    }

    @Test func aSlowReadMeansThatIOSAsked() async {
        let world = await ClipboardWorld.on()
        world.copy("one")
        world.secondsToRead = 0.6
        await world.look(.opened)
        #expect(await world.cards() == ["one"])
        #expect(await world.keyboard.note == .asksEachTime)
        await world.look(.watched)
        #expect(await world.keyboard.note == .asksEachTime, "the next look must not take the note away")
    }

    // MARK: What is not kept

    /// Catches a marked password in the history, also when the user taps for it, and whatever the letter case.
    @Test(
        arguments: [
            ClipboardWorld.secretType, "org.nspasteboard.TransientType", "ORG.NSPASTEBOARD.AUTOGENERATEDTYPE",
            "org.chromium.internal.confidential", "com.apple.is-sensitive",
            "com.agilebits.onepassword",
        ])
    func aMarkedCopyIsNeverRead(type: String) async {
        for occasion in Occasion.allCases {
            // A world of its own, because the first look settles it for all later ones.
            let world = await worldThatReadsByItself()
            world.copy("hidden", types: ["public.utf8-plain-text", type])
            #expect(await !world.look(occasion))
            #expect(await world.keyboard.note == .secret)
            #expect(await !world.look(.asked))
            await world.restartPhone()
            #expect(await !world.look(.asked))
            #expect(world.reads == 1)
            #expect(await world.cards() == ["first"])
        }
    }

    /// Catches a text for the user that promises more than the code can do. Most password apps set no mark, and in
    /// a hidden password field iOS shows its own keyboard, so Ezra sees nothing of it. If this test ever changes,
    /// `docs/PRIVACY.md` and the text beside the switch change with it.
    @Test func aPasswordWithoutAMarkIsKept() async {
        let world = await ClipboardWorld.on()
        world.copy("made-up password")
        // It is pasted in another field, where no look happens. Then the user opens the clipboard elsewhere.
        await world.look(.opened)
        #expect(await world.cards() == ["made-up password"])
    }

    @Test func onlyTextLinksAndPicturesAreRead() async {
        let world = await ClipboardWorld.on()
        world.copy(nil, types: ["public.mpeg-4"])
        for occasion in Occasion.allCases { #expect(await !world.look(occasion)) }
        #expect(await world.keyboard.note == .otherKind)
        let link = PasteboardFacts(
            change: world.change + 1, itemCount: 1, types: ["public.url"], hasText: false, hasLink: true)
        #expect(await world.keyboard.begin(link, on: .opened, now: world.now) != nil)
    }

    /// Catches one item that slows every opening, and an offer that can never succeed.
    @Test func aTextThatIsTooLongIsNotKept() async {
        let world = await ClipboardWorld.on()
        world.copy(String(repeating: "ä", count: 15_000))
        await world.look(.opened)
        #expect(await world.cards()?.count == 1, "30,000 bytes still fit")
        world.copy(String(repeating: "ä", count: 15_000) + "b")
        await world.look(.opened)
        #expect(await world.keyboard.note == .tooLong)
        #expect(await !world.look(.asked), "it will not get shorter")
        #expect(await world.keyboard.note == .tooLong)
        #expect(await world.cards()?.count == 1)
    }

    @Test(arguments: ["", " ", "\n\t \u{a0}"])
    func spacesAloneAreIgnored(text: String) async {
        let world = await ClipboardWorld.on()
        world.copy(text)
        await world.look(.opened)
        #expect(await world.keyboard.note == nil)
        #expect(await !world.look(.asked))
        #expect(world.files.isEmpty)
    }

    // MARK: iOS says no, or takes long

    /// Catches iOS's question again and again for a copy that the user refused.
    @Test func aRefusedReadIsRepeatedOnlyOnATap() async {
        let world = await ClipboardWorld.on()
        world.copy("one")
        world.isRefused = true
        await world.look(.opened)
        #expect(await world.keyboard.note == .refused)
        #expect(await !world.look(.opened))
        #expect(await !world.look(.watched))
        #expect(await world.keyboard.note == .refused)
        await world.restartKeyboard()
        #expect(await !world.look(.opened))
        #expect(await world.keyboard.note == .lastCopy)
        world.isRefused = false
        #expect(await world.look(.asked))
        #expect(await world.cards() == ["one"])
    }

    /// Catches a password that was copied between the check and the read, and was never checked.
    @Test func anotherCopyDuringTheReadIsDropped() async throws {
        let world = await ClipboardWorld.on()
        world.copy("one")
        let permit = try #require(await world.keyboard.begin(world.facts, on: .opened, now: world.now))
        world.copy("hidden", types: [ClipboardWorld.secretType])
        await world.keyboard.finish(world.reading, permit, now: world.now)
        #expect(world.files.isEmpty)
        #expect(await world.keyboard.note == .newCopy)
        #expect(await !world.look(.asked))
        #expect(await world.keyboard.note == .secret)
    }

    /// The user answers iOS only after something else has happened. Catches text that is saved after the user said
    /// no to it.
    @Test(arguments: ["off", "cleared in the app", "cleared in the keyboard", "erased, signal lost", "nil"])
    func whatHappensDuringTheReadCounts(event: String) async throws {
        let world = await ClipboardWorld.on()
        world.copy("one")
        let permit = try #require(await world.keyboard.begin(world.facts, on: .opened, now: world.now))
        world.now += 30
        switch event {
        case "off", "cleared in the app":
            world.processes.changeClipboard(isOn: event != "off")
            await world.followApp()
        case "cleared in the keyboard":
            // Another keyboard, for example in the app itself.
            let other = world.makeKeyboard()
            await other.follow(world.published)
            #expect(await other.eraseAll())
        case "erased, signal lost":
            try world.change(isOn: false)
        default:
            await world.keyboard.follow(nil)
        }
        await world.keyboard.finish(world.reading, permit, now: world.now)
        #expect(world.files.isEmpty)
        await world.restartKeyboard()
        #expect(await !world.look(.opened))
        #expect(world.files.isEmpty)
    }

    /// Catches a permit that works twice: the second text would come back after Clear all.
    @Test func aPermitIsForOneRead() async throws {
        let world = await ClipboardWorld.on()
        world.copy("one")
        let permit = try #require(await world.keyboard.begin(world.facts, on: .opened, now: world.now))
        await world.keyboard.finish(world.reading, permit, now: world.now)
        #expect(await world.keyboard.eraseAll())
        await world.keyboard.finish(world.reading, permit, now: world.now)
        #expect(await world.cards() == [])
    }

    // MARK: New copies by themselves

    /// The history itself. Catches a copy that joins twice or never, and a keyboard that forgets with its process, or
    /// with a restart of the iPhone, that iOS does not ask.
    @Test(arguments: [Occasion.appeared, .watched])
    fileprivate func newCopiesJoinByThemselves(occasion: Occasion) async throws {
        let world = await worldThatReadsByItself()
        for text in ["two", "three"] {
            world.copy(text)
            #expect(await world.look(occasion))
            #expect(await !world.look(occasion))
            #expect(await world.keyboard.note == nil)
        }
        await world.restartKeyboard()
        world.copy("four")
        #expect(await world.look(occasion))
        await world.restartPhone()
        world.copy("five")
        #expect(await world.look(occasion))
        #expect(await world.cards() == ["five", "four", "three", "two", "first"])

        // What the button above the keys shows for a second.
        world.copy("six")
        let permit = try #require(
            await world.keyboard.begin(
                world.facts, on: occasion, around: world.surroundings, now: world.now))
        #expect(await world.keyboard.finish(world.reading, permit, now: world.now))
    }

    /// What proves nothing about the setting in iOS. Catches a question from iOS in the middle of typing, because the
    /// keyboard believes that there is none.
    @Test(
        arguments: [
            "none", "own copy", "two own copies", "second read", "slow", "refused", "only spaces", "empty",
            "another copy",
            "nothing known around it",
        ])
    func onlyAQuickFirstReadOfAForeignCopyProvesThatIOSDoesNotAsk(read: String) async throws {
        let world = await ClipboardWorld.on()
        world.copy("one")
        switch read {
        case "own copy", "two own copies":
            world.copyInApp("one")
            #expect(await world.look(.opened))
            // The app now speaks only of the second one. The first must have proved nothing either.
            if read == "two own copies" { world.copyInApp("two") }
        case "second read":
            // iOS asked, and does not ask again for the same copy.
            world.secondsToRead = 2
            world.isRefused = true
            #expect(await world.look(.opened))
            world.secondsToRead = 0.02
            world.isRefused = false
            #expect(await world.look(.asked))
            #expect(await world.cards() == ["one"])
        case "slow":
            world.secondsToRead = 0.51
            #expect(await world.look(.opened))
        case "refused":
            world.isRefused = true
            #expect(await world.look(.opened))
        case "only spaces", "empty":
            world.copy(read == "empty" ? "" : " \n")
            #expect(await world.look(.opened))
        case "another copy":
            let permit = try #require(
                await world.keyboard.begin(
                    world.facts, on: .opened, around: world.surroundings, now: world.now))
            world.copy("two")
            await world.keyboard.finish(world.reading, permit, now: world.now)
        case "nothing known around it":
            let permit = try #require(await world.keyboard.begin(world.facts, on: .opened, now: world.now))
            await world.keyboard.finish(world.reading, permit, now: world.now)
            #expect(await world.cards() == ["one"])
        default:
            #expect(await world.look(.opened))
        }
        #expect(await readsByItself(world) == (read == "none"))
    }

    /// A caller that does not say what is around the clipboard. Catches a copy that is read in a field for passwords
    /// because the caller has forgotten to look.
    @Test func withoutSurroundingsNothingIsReadByItself() async {
        let world = await worldThatReadsByItself()
        world.copy("two")
        for occasion in [Occasion.appeared, .watched] {
            #expect(await world.keyboard.begin(world.facts, on: occasion, now: world.now) == nil)
        }
        #expect(await world.keyboard.note == .newCopy)
        #expect(await world.look(.watched), "it is still a new copy")
    }

    /// The user takes "Allow" back in Settings, or iOS changes its mind. Catches a question for each new copy instead of
    /// one.
    @Test(arguments: [false, true], [false, true])
    func aQuestionFromIOSEndsIt(isRefused: Bool, isSwitchedOffMeanwhile: Bool) async throws {
        let world = await worldThatReadsByItself()
        world.copy("two")
        world.isRefused = isRefused
        // Someone who says no can be as quick as iOS.
        world.secondsToRead = isRefused ? 0.2 : 2.5
        let permit = try #require(
            await world.keyboard.begin(
                world.facts, on: .watched, around: world.surroundings, now: world.now))
        if isSwitchedOffMeanwhile {
            try world.change(isOn: false)
            await world.followApp()
        }
        await world.keyboard.finish(world.reading, permit, now: world.now)
        if isSwitchedOffMeanwhile {
            try world.change(isOn: true)
            await world.followApp()
            #expect(await world.cards() == [])
        } else {
            #expect(await world.cards() == (isRefused ? ["first"] : ["two", "first"]))
            #expect(await world.keyboard.note == (isRefused ? .refused : .asksEachTime))
        }
        #expect(await !readsByItself(world))
        // One opening without a question, and it goes on.
        #expect(await world.look(.opened))
        #expect(await readsByItself(world))
    }

    /// iOS ends the keyboard while its question is on the screen. Catches the same question from each keyboard that
    /// comes after it.
    @Test func aKeyboardThatEndsDuringTheQuestionDoesNotCauseTheNextOne() async throws {
        let world = await worldThatReadsByItself()
        world.copy("two")
        _ = try #require(
            await world.keyboard.begin(
                world.facts, on: .appeared, around: world.surroundings, now: world.now))
        await world.restartKeyboard()
        #expect(world.reads == 1)
        #expect(await world.keyboard.note == .lastCopy)
        #expect(await !readsByItself(world))
    }

    /// The user answers after the keyboard has left the screen, and another one has come. Catches an answer that is lost,
    /// and a question that nobody remembers.
    @Test func anAnswerThatComesLateCounts() async throws {
        let world = await worldThatReadsByItself()
        world.copy("two")
        let first = world.keyboard
        let permit = try #require(
            await first.begin(world.facts, on: .appeared, around: world.surroundings, now: world.now))
        let reading = world.reading
        await world.restartKeyboard()
        world.now += 40
        #expect(
            await first.finish(
                PasteboardReading(change: reading.change, content: reading.content, seconds: 40), permit,
                now: world.now))
        #expect(await world.cards() == ["two", "first"])
        await world.look(.watched)
        #expect(await world.keyboard.note == nil, "nothing is left to offer")
        #expect(await !readsByItself(world))
    }

    /// The signal of the app was lost, so the keyboard hears only after the read that the copy was the app's own. Catches
    /// a wrong conclusion that stays.
    @Test func theAppsWordComesAfterTheRead() async throws {
        let world = await ClipboardWorld.on()
        world.copy("one")
        let early = ClipboardSurroundings(ownCopy: nil, isFieldPrivate: false)
        let permit = try #require(
            await world.keyboard.begin(world.facts, on: .opened, around: early, now: world.now))
        await world.keyboard.finish(world.reading, permit, now: world.now)
        world.processes.host?.publishOwnCopy(now: world.now)
        #expect(await !readsByItself(world))
    }

    /// Catches a copy from the app's own field that ends the history: it proves nothing, but it takes nothing back
    /// either.
    @Test func anOwnCopyJoinsAndChangesNothing() async {
        let world = await worldThatReadsByItself()
        world.copyInApp("two")
        #expect(await world.look(.watched))
        #expect(await world.look(.watched) == false)
        #expect(await world.cards() == ["two", "first"])
        #expect(await readsByItself(world))
    }

    /// Catches an old copy that joins by itself after the iPhone was restarted, above all one that the user has erased.
    @Test func aLowerCountIsNeverReadByItself() async {
        let world = await worldThatReadsByItself()
        #expect(await world.keyboard.eraseAll())
        await world.restartPhone()
        for occasion in [Occasion.appeared, .watched] { #expect(await !world.look(occasion)) }
        #expect(await world.keyboard.note == .lastCopy)
        #expect(await world.cards() == [])
        #expect(await readsByItself(world), "the next one is new")
    }

    /// Catches a code or the number of a card that joins by itself, there or in the next field.
    @Test(arguments: [Occasion.appeared, .watched])
    fileprivate func aCopyThatIsMetInAPrivateFieldIsOnlyOffered(occasion: Occasion) async {
        let world = await worldThatReadsByItself()
        world.isFieldPrivate = true
        world.copy("made-up code")
        #expect(await !world.look(occasion))
        #expect(await world.keyboard.note == .lastCopy)
        world.isFieldPrivate = false
        for occasion in [Occasion.appeared, .watched, .opened] { #expect(await !world.look(occasion)) }
        await world.restartKeyboard()
        #expect(await world.cards() == ["first"])
        #expect(await world.look(.asked), "the user can still add it")
        #expect(await world.cards() == ["made-up code", "first"])
        #expect(await readsByItself(world))
    }

    /// Catches a private field in which the user can no longer open his own clipboard.
    @Test func inAPrivateFieldTheUserCanStillAddACopy() async {
        let world = await ClipboardWorld.on()
        world.isFieldPrivate = true
        world.copy("one")
        await world.look(.appeared)
        #expect(await world.look(.opened))
        #expect(await world.cards() == ["one"])
    }

    /// Catches a read that nobody remembers, and a keyboard that stops for good after a full disk.
    @Test func onAFullDiskNothingJoinsAndNothingIsLost() async throws {
        let world = await worldThatReadsByItself()
        world.copy("two")
        world.disk.fill()
        #expect(await !world.look(.watched))
        #expect(await world.keyboard.note == .notKept)
        world.disk.fill(false)
        #expect(await world.look(.watched))
        #expect(await world.cards() == ["two", "first"])
    }

    /// A read that ends without a card is still a quick one. Catches a history that stops after one long text.
    @Test(arguments: ["too long", "only spaces", "another copy"])
    func aReadWithoutACardDoesNotEndIt(how: String) async throws {
        let world = await worldThatReadsByItself()
        world.copy(how == "too long" ? String(repeating: "a", count: 30_001) : " ")
        let permit = try #require(
            await world.keyboard.begin(
                world.facts, on: .watched, around: world.surroundings, now: world.now))
        if how == "another copy" { world.copy("two") }
        #expect(await !world.keyboard.finish(world.reading, permit, now: world.now))
        #expect(await readsByItself(world))
    }

    // MARK: Pinning

    /// Catches a pinned text that goes with the others, or that stays after the user has erased everything in the app.
    @Test(arguments: [false, true])
    func aPinnedCopyStaysUntilTheUserSaysSo(isOn: Bool) async throws {
        let world = await ClipboardWorld.on()
        for text in ["one", "two"] {
            world.copy(text)
            await world.look(.opened)
        }
        let card = try #require(await world.items()?.first { $0.text == "two" })
        #expect(await world.keyboard.pin(card.id, now: world.now) == .done)
        // The app that it came from empties the clipboard.
        world.emptyClipboard()
        await world.look(.appeared)
        #expect(await world.cards() == ["two", "one"])
        #expect(await world.keyboard.eraseAll())
        #expect(await world.items()?.map(\.id) == [card.id])
        world.now += 30 * day
        await world.restartPhone()
        await world.keyboard.follow(nil)
        await world.keyboard.sweep(now: world.now)
        #expect(try world.visitApp())
        await world.followApp()
        #expect(await world.cards() == ["two"])
        #expect(await world.items()?.first?.isPinned == true)

        #expect(try world.change(isOn: isOn))
        #expect(world.files.isEmpty)
        await world.followApp()
        #expect(await world.cards() == (isOn ? [] : nil))
    }

    /// Catches a copy that is offered or read again although it is pinned, and a card that comes back after it was
    /// deleted.
    @Test func aPinnedCopyIsDealtWithLikeAnyOther() async throws {
        let world = await ClipboardWorld.on()
        world.copy("one")
        world.disk.crash(after: 7)
        await world.look(.opened)
        await world.restartKeyboard()
        #expect(await world.keyboard.note == .lastCopy, "the copy was saved and not noted")
        let card = try #require(await world.items()?.first)
        #expect(await world.keyboard.pin(card.id, now: world.now) == .done)
        #expect(await world.look(.asked))
        #expect(await world.items()?.map(\.id) == [card.id], "the same text is not added again")
        #expect(world.files.count == 1)
        #expect(await world.keyboard.note == nil)

        world.copy("one")
        let permit = try #require(await world.keyboard.begin(world.facts, on: .opened, now: world.now))
        #expect(await !world.keyboard.finish(world.reading, permit, now: world.now), "no new card")
        #expect(await world.keyboard.delete(card.id))
        for occasion in Occasion.allCases { #expect(await !world.look(occasion)) }
        #expect(world.files.isEmpty)
    }

    /// The copy was saved, pinned and never noted, and then the user deletes the card. Catches the offer to add it again.
    @Test func deletingAPinnedCopyWithdrawsItsOffer() async throws {
        let world = await ClipboardWorld.on()
        world.copy("one")
        world.disk.crash(after: 7)
        await world.look(.opened)
        await world.restartKeyboard()
        let card = try #require(await world.items()?.first)
        #expect(await world.keyboard.pin(card.id, now: world.now) == .done)
        #expect(await world.keyboard.delete(card.id))
        #expect(await world.keyboard.note == nil)
        for occasion in Occasion.allCases { #expect(await !world.look(occasion)) }
    }

    /// Catches a 21st pin without a word, and a card that cannot be moved although its copy is there.
    @Test func whatPinningAnswers() async throws {
        let world = await ClipboardWorld.on()
        for number in 1...21 {
            world.copy("copy \(number)")
            await world.look(.opened)
        }
        let cards = try #require(await world.items())
        for card in cards.dropFirst() {
            #expect(await world.keyboard.pin(card.id, now: world.now) == .done)
        }
        #expect(await world.keyboard.pin(cards[0].id, now: world.now) == .tooMany)
        #expect(await world.keyboard.unpin(cards[1].id, now: world.now) == .done)
        #expect(await world.keyboard.pin(cards[0].id, now: world.now) == .done)
        #expect(await world.items()?.count == 21)

        world.now += day
        #expect(await world.items()?.count == 20)
        #expect(await world.keyboard.pin(cards[1].id, now: world.now) == .failed, "its time was over")
        #expect(await world.keyboard.pin("no such card", now: world.now) == .failed)
        try world.change(isOn: false)
        #expect(await world.keyboard.unpin(cards[0].id, now: world.now) == .failed)
        #expect(world.files.isEmpty)
    }

    /// Two keyboards show the same card. Catches a card that is there twice, and one that survives its deletion.
    @Test func twoKeyboardsPinTheSameCard() async throws {
        let world = await ClipboardWorld.on()
        world.copy("one")
        await world.look(.opened)
        let other = world.makeKeyboard()
        await other.follow(world.published)
        let card = try #require(await world.items()?.first)
        #expect(await world.keyboard.pin(card.id, now: world.now) == .done)
        #expect(await other.pin(card.id, now: world.now) == .done)
        #expect(await world.items()?.map(\.id) == [card.id])
        #expect(await other.unpin(card.id, now: world.now) == .done)
        #expect(await world.keyboard.delete(card.id), "it still has the card as a pinned one")
        #expect(world.files.isEmpty)
        #expect(await other.pin(card.id, now: world.now) == .failed)
    }

    // MARK: How long

    /// Catches a time that counts only for new copies, or only in the app, and one that takes pinned copies along.
    @Test(arguments: [(ClipboardOptions.Lifetime.hour, 3600), (.day, 86_400), (.week, 604_800)])
    func theChosenTimeCountsForEveryCopy(lifetime: ClipboardOptions.Lifetime, seconds: TimeInterval)
        async throws
    {
        let world = await ClipboardWorld.on()
        for text in ["one", "two"] {
            world.copy(text)
            await world.look(.opened)
        }
        let card = try #require(await world.items()?.first { $0.text == "one" })
        #expect(await world.keyboard.pin(card.id, now: world.now) == .done)
        #expect(try world.choose(lifetime: lifetime))
        await world.followApp()
        let due = try #require(await world.keyboard.sweep(now: world.now))
        #expect(abs(due.timeIntervalSince(world.now) - seconds) < 0.01)
        world.now = due - 1
        #expect(await world.cards() == ["one", "two"])
        world.now = due
        #expect(await world.cards() == ["one"])
        #expect(world.textsOnDisk == ["one"])
    }

    // MARK: What was erased stays erased

    /// Catches an erased copy that comes back, above all through the count that starts again with the iPhone.
    @Test(arguments: ["cleared", "deleted", "cleared in the app", "expired"], [false, true])
    func anErasedCopyDoesNotComeBack(how: String, restartsPhone: Bool) async throws {
        let world = await ClipboardWorld.on()
        world.copy("one")
        await world.look(.opened)
        switch how {
        case "cleared": #expect(await world.keyboard.eraseAll())
        case "deleted":
            let card = try #require(await world.items()?.first)
            #expect(await world.keyboard.delete(card.id))
        case "cleared in the app":
            try world.clearInApp()
        default:
            world.now += day
            world.eraser.sweep(now: world.now)
        }
        #expect(world.files.isEmpty)
        if restartsPhone { await world.restartPhone() } else { await world.restartKeyboard() }
        for occasion in [Occasion.appeared, .opened, .watched] {
            #expect(await !world.look(occasion))
        }
        #expect(await world.cards() == [])
        // Only a tap brings it back, and only while iOS still has it as something from before.
        #expect(await world.look(.asked) == restartsPhone)
        #expect(await world.cards() == (restartsPhone ? ["one"] : []))
    }

    /// No keyboard was there between the copy and Clear all in the app, and iOS does not ask. Catches a password that
    /// joins the new history after the page has said "Every copy was erased", and a Clear all that stops more than that
    /// one copy.
    @Test func whatWasThereWhenTheAppClearedDoesNotJoin() async throws {
        let world = await worldThatReadsByItself()
        world.copy("made-up password")
        #expect(try world.clearInApp())
        #expect(try world.choose(layout: .list), "no other choice may take that away again")
        await world.restartKeyboard()
        for occasion in [Occasion.appeared, .watched, .opened] { #expect(await !world.look(occasion)) }
        #expect(
            await world.keyboard.note == .lastCopy, "nobody can tell whether it was copied before or after")
        #expect(world.files.isEmpty)
        world.copy("two")
        #expect(await world.look(.appeared))
        #expect(await world.cards() == ["two"])

        // The count starts again before a keyboard has heard of it. The copy is then offered, like any other.
        world.copy("made-up password")
        #expect(try world.clearInApp())
        await world.restartPhone()
        for occasion in [Occasion.appeared, .watched, .opened] { #expect(await !world.look(occasion)) }
        #expect(await world.cards() == [])
    }

    /// The keyboard has seen the last copy before Clear all in the app, and looks again after it. Catches the next copy
    /// only offered, although it can only be a new one.
    @Test(arguments: [false, true]) func aCopyAfterAClearOfKnownOnesJoins(isEmpty: Bool) async throws {
        let world = await ClipboardWorld.on()
        world.copy("one")
        await world.look(.opened)
        if isEmpty {
            world.emptyClipboard()
            await world.look(.watched)
        }
        #expect(try world.clearInApp())
        await world.restartKeyboard()
        #expect(await world.keyboard.note == nil, "what was erased is not offered")
        world.copy("two")
        #expect(await world.look(.opened))
        #expect(await world.cards() == ["two"])
    }

    /// The page says that the last copy joins after the history was switched on. Catches a switch that counts as Clear all.
    @Test func whatWasThereWhenTheHistoryWasSwitchedOnJoins() async throws {
        let world = await worldThatReadsByItself()
        #expect(try world.change(isOn: false))
        world.copy("one")
        #expect(try world.change(isOn: true))
        await world.restartKeyboard()
        #expect(await world.cards() == ["one"])
    }

    /// Clear all, then off and on again, and no keyboard was there. Catches a switch that forgets what Clear all covered,
    /// and one that covers it again each time.
    @Test func theSwitchDoesNotBringBackWhatTheAppCleared() async throws {
        let world = await worldThatReadsByItself()
        world.copy("made-up password")
        #expect(try world.clearInApp())
        #expect(try world.change(isOn: false))
        #expect(try world.change(isOn: true))
        await world.restartKeyboard()
        for occasion in [Occasion.appeared, .watched, .opened] { #expect(await !world.look(occasion)) }
        #expect(await world.keyboard.note == .lastCopy)
        #expect(world.files.isEmpty)

        #expect(try world.change(isOn: false))
        world.copy("two")
        #expect(try world.change(isOn: true))
        await world.restartKeyboard()
        #expect(await world.cards() == ["two"])
    }

    /// The app died before it could tell the keyboard, which went on and kept one more copy. The next visit erases that
    /// one too. Catches a copy that comes back because the keyboard has dealt with it before it heard of Clear all.
    @Test func aCopyThatALateClearErasesDoesNotComeBack() async throws {
        let world = await worldThatReadsByItself()
        #expect(throws: TestDisk.Crash.self) { try world.clearInApp(dying: .beforePublishing) }
        world.copy("one")
        #expect(await world.look(.appeared))
        #expect(try world.reopenApp())
        #expect(world.files.isEmpty)
        await world.restartKeyboard()
        #expect(await !world.look(.opened))
        #expect(await world.cards() == [])
    }

    /// Password apps empty the clipboard after a while. Catches a password that lives on in the history, and a rule
    /// that takes another copy with it.
    @Test func anEmptiedClipboardTakesItsCopyAlong() async {
        let world = await ClipboardWorld.on()
        world.copy("one")
        await world.look(.opened)
        world.copy("two")
        await world.look(.opened)
        world.emptyClipboard()
        #expect(await !world.look(.appeared))
        #expect(await world.cards() == ["one"])
        #expect(await !world.look(.opened))
        #expect(await world.cards() == ["one"], "the empty clipboard takes nothing else")

        // A secret came in between, and the clipboard was emptied after it.
        world.copy("three")
        await world.look(.opened)
        world.copy("hidden", types: [ClipboardWorld.secretType])
        await world.look(.appeared)
        world.emptyClipboard()
        await world.look(.appeared)
        #expect(await world.cards() == ["three", "one"])

        // The same without a look in between. The count is two further, so what left was not the last kept copy.
        world.copy("four")
        await world.look(.opened)
        world.copy("not seen")
        world.emptyClipboard()
        await world.look(.appeared)
        #expect(await world.cards() == ["four", "three", "one"])
    }

    /// Unpinning gives the file another time in its name. Catches a password that stays because it was pinned for a moment.
    @Test func anEmptiedClipboardTakesACopyThatWasUnpinned() async throws {
        let world = await ClipboardWorld.on()
        world.copy("one")
        await world.look(.opened)
        let id = try #require(await world.items()?.first).id
        world.now += 1
        #expect(await world.keyboard.pin(id, now: world.now) == .done)
        world.now += 1
        #expect(await world.keyboard.unpin(id, now: world.now) == .done)
        world.emptyClipboard()
        await world.look(.appeared)
        #expect(await world.cards() == [])
        #expect(world.files.isEmpty)
    }

    /// The limit of that rule, which is why no text for the user mentions it: captured at one count, emptied
    /// without a look, and something new at the next one.
    @Test func anEmptiedClipboardThatNobodySawChangesNothing() async {
        let world = await ClipboardWorld.on()
        world.copy("made-up password")
        await world.look(.opened)
        world.emptyClipboard()
        world.copy("two")
        await world.look(.opened)
        #expect(await world.cards() == ["two", "made-up password"])
        world.now += day
        #expect(await world.cards() == [])
    }

    /// Catches a first copy after a restart that is only offered, although the clipboard was seen empty before it.
    @Test func afterARestartWithAnEmptyClipboardACopyIsNew() async {
        let world = await ClipboardWorld.on()
        world.copy("one")
        await world.look(.opened)
        world.emptyClipboard()
        await world.restartPhone()
        world.copy("two")
        #expect(await world.look(.opened))
        #expect(await world.cards()?.first == "two")
    }

    // MARK: The app's word

    /// Catches a history that is on before the user has said so, and one that is erased because the app could not
    /// read its settings yet.
    @Test func withoutAWordFromTheAppNothingIsKeptAndNothingErased() async {
        let world = ClipboardWorld()
        await world.followApp()
        world.copy("one")
        for occasion in Occasion.allCases { #expect(await !world.look(occasion)) }
        #expect(await world.keyboard.content(now: world.now) == .off)
        #expect(!FileManager.default.fileExists(atPath: world.directory.path))

        world.processes.changeClipboard(isOn: true)
        await world.followApp()
        await world.look(.opened)
        await world.keyboard.follow(nil)
        #expect(await world.keyboard.content(now: world.now) == .off)
        #expect(world.textsOnDisk == ["one"])
        await world.followApp()
        #expect(await world.cards() == ["one"])

        // It still expires, without a word from the app.
        // Nobody knows how long the user wants to keep it, so the longest time counts.
        await world.keyboard.follow(nil)
        world.now += 7 * day - 1
        await world.keyboard.sweep(now: world.now)
        #expect(world.textsOnDisk == ["one"])
        world.now += 1
        await world.keyboard.sweep(now: world.now)
        #expect(world.files.isEmpty)
    }

    /// Catches a history that is collected after the user switched it off. The app could erase the folder and not
    /// write the file, so all the keyboard has is the old "on".
    @Test func anOldStatusDoesNotBringTheHistoryBack() async throws {
        let world = await ClipboardWorld.on()
        world.copy("one")
        await world.look(.opened)
        let published = world.published
        let isDone = try world.withoutStatus { try world.change(isOn: false) }
        #expect(!isDone, "the app must be able to say that it failed")
        #expect(world.published == published)

        await world.restartKeyboard()
        world.copy("two")
        for occasion in Occasion.allCases { #expect(await !world.look(occasion)) }
        #expect(await world.keyboard.content(now: world.now) == .off)
        #expect(world.files.isEmpty)

        // The user switches the history on again.
        #expect(try world.change(isOn: true))
        await world.followApp()
        #expect(await world.look(.opened))
        #expect(await world.cards() == ["two"])
    }

    /// The app died after it had published, or its signal was lost. The keyboard finishes the work.
    @Test(arguments: [false, true])
    func theKeyboardErasesWhatTheAppCouldNot(isOn: Bool) async {
        let world = await ClipboardWorld.on()
        world.copy("one")
        await world.look(.opened)
        world.processes.changeClipboard(isOn: isOn)
        world.processes.killHost()
        #expect(await world.cards() == ["one"], "it has not heard of it yet")
        await world.followApp()
        #expect(world.files.isEmpty)
        #expect(await world.keyboard.content(now: world.now) == (isOn ? .items([]) : .off))
        await world.followApp()
        #expect(await world.keyboard.content(now: world.now) == (isOn ? .items([]) : .off))
    }

    /// iOS had paused a keyboard after it had read the status. In the meantime the user cleared the history, and
    /// another keyboard began the new one. Catches a late step that erases it, or goes on with the old one.
    @Test(arguments: [false, true])
    func aKeyboardWithAnOldStatusDoesNoHarm(wasOn: Bool) async throws {
        let world = await ClipboardWorld.on()
        world.processes.changeClipboard(isOn: wasOn)
        let old = world.published
        try world.change(isOn: true)
        await world.followApp()
        world.copy("one")
        await world.look(.opened)

        let late = world.makeKeyboard()
        await late.follow(old)
        #expect(await late.content(now: world.now) == .off)
        world.copy("two")
        #expect(await !world.look(.opened, with: late))
        await world.followApp()
        #expect(await world.cards() == ["one"])
        await world.look(.opened)
        #expect(await world.cards() == ["two", "one"])
    }

    /// iOS had paused a keyboard before it made the folder of its first generation, so the app found nothing to erase
    /// when the user switched the history off. Catches what the keyboard then keeps, if it outlives the next status.
    @Test func aGenerationThatBeginsTooLateEndsWithTheNextStatus() async throws {
        let world = ClipboardWorld()
        world.processes.changeClipboard(isOn: true)
        let old = world.published
        try world.change(isOn: false)
        await world.keyboard.follow(old)
        world.copy("one")
        await world.look(.opened)
        #expect(world.textsOnDisk == ["one"], "the keyboard cannot know yet")

        await world.followApp()
        #expect(world.files.isEmpty)
        #expect(await world.keyboard.content(now: world.now) == .off)
        #expect(await !world.look(.opened))
    }

    // MARK: Crashes, a full disk, and files that are damaged or missing

    /// The keyboard dies before each change that it makes when the clipboard is opened. Catches a copy that ends
    /// every keyboard that opens the clipboard, and one that can never be kept.
    @Test func aCrashAtEachStepOfAReadLeavesAnOffer() async {
        var crashes = 0
        while true {
            let world = await ClipboardWorld.on()
            world.copy("one")
            await world.look(.opened)
            world.copy("two")
            world.disk.crash(after: crashes)
            await world.look(.opened)
            guard world.disk.hasCrashed else { break }

            let reads = world.reads
            await world.restartKeyboard()
            if reads == 1 {
                #expect(world.reads == 2, "nothing was read yet, so this was still a new copy")
            } else {
                #expect(world.reads == 2, "crash \(crashes)")
                #expect(await !world.look(.opened), "crash \(crashes)")
                #expect(await world.keyboard.note == .lastCopy)
                #expect(await world.look(.asked))
            }
            #expect(await world.cards() == ["two", "one"], "crash \(crashes)")
            crashes += 1
        }
        // The state is three changes: its folder, the mark for the backup, the file. The copy is two.
        #expect(crashes == 8)
    }

    /// The keyboard dies at each step of the first use of a generation. Catches a folder without a note, or a note
    /// without a folder, which would leave the history off for good.
    @Test func aCrashAtEachStepOfTheStartIsRepaired() async {
        var crashes = 0
        while true {
            let world = ClipboardWorld()
            world.processes.changeClipboard(isOn: true)
            world.disk.crash(after: crashes)
            await world.followApp()
            guard world.disk.hasCrashed else { break }
            await world.restartKeyboard()
            world.copy("one")
            #expect(await world.look(.opened))
            #expect(await world.cards() == ["one"], "crash \(crashes)")
            crashes += 1
        }
        #expect(crashes == 7)
    }

    /// The keyboard dies at each step of its own Clear all. What is left is still shown, so that the user can tap
    /// again, and the last copy does not come back.
    @Test func aCrashWhileClearingBringsNothingBack() async {
        var crashes = 0
        while true {
            let world = await ClipboardWorld.on()
            for text in ["one", "two", "three"] {
                world.copy(text)
                await world.look(.opened)
            }
            world.disk.crash(after: crashes)
            let isDone = await world.keyboard.eraseAll()
            guard world.disk.hasCrashed else {
                #expect(isDone)
                #expect(world.files.isEmpty)
                break
            }
            #expect(!isDone)
            let left = world.textsOnDisk
            await world.restartKeyboard()
            #expect(await !world.look(.opened))
            #expect(Set(await world.cards() ?? []) == Set(left))
            #expect(await world.keyboard.eraseAll())
            #expect(world.files.isEmpty)
            crashes += 1
        }
        #expect(crashes == 6)
    }

    /// Dies after saving the copy and before noting it, and then the user clears everything. Catches the copy in
    /// the next opening.
    @Test(arguments: [false, true])
    func aCopyThatWasNeverNotedIsErasedForGood(inTheApp: Bool) async throws {
        let world = await ClipboardWorld.on()
        world.copy("one")
        world.disk.crash(after: 7)
        await world.look(.opened)
        #expect(world.textsOnDisk == ["one"])
        await world.restartKeyboard()
        #expect(await world.keyboard.note == .lastCopy)
        if inTheApp {
            try world.change(isOn: true)
            await world.followApp()
        } else {
            #expect(await world.keyboard.eraseAll())
        }
        for occasion in Occasion.allCases { #expect(await !world.look(occasion)) }
        #expect(await world.cards() == [])
    }

    /// The copy was saved and not noted, so it is a card and is offered as well. Catches a note that still says "Add
    /// the last copy" after the user has deleted the card or another keyboard has finished, and does nothing.
    @Test(arguments: [false, true])
    func anOfferGoesWithItsCopy(byAnotherKeyboard: Bool) async throws {
        let world = await ClipboardWorld.on()
        world.copy("one")
        world.disk.crash(after: 7)
        await world.look(.opened)
        await world.restartKeyboard()
        #expect(await world.keyboard.note == .lastCopy)
        if byAnotherKeyboard {
            let other = world.makeKeyboard()
            await other.follow(world.published)
            await world.look(.asked, with: other)
            await world.look(.watched)
        } else {
            let card = try #require(await world.items()?.first)
            #expect(await world.keyboard.delete(card.id))
        }
        #expect(await world.keyboard.note == nil)
        #expect(await !world.look(.asked))
        #expect(await world.cards() == (byAnotherKeyboard ? ["one"] : []))
    }

    /// Catches a read that nobody remembers, a copy that is lost without a word, and a Clear all that needs space.
    @Test func aFullDiskIsReportedAndLosesNothing() async throws {
        let world = await ClipboardWorld.on()
        world.copy("one")
        await world.look(.opened)
        world.copy("two")
        world.disk.fill()
        #expect(await !world.look(.opened), "no read without a note of it")
        #expect(await world.keyboard.note == .notKept)
        #expect(await world.cards() == ["one"])

        // The disk fills up only during the read.
        world.disk.fill(false)
        let permit = try #require(await world.keyboard.begin(world.facts, on: .opened, now: world.now))
        world.disk.fill()
        await world.keyboard.finish(world.reading, permit, now: world.now)
        #expect(await world.keyboard.note == .notKept)
        #expect(await world.cards() == ["one"])
        world.disk.fill(false)
        #expect(await !world.look(.opened))
        #expect(await world.keyboard.note == .notKept, "the reason is still there")
        #expect(await world.look(.asked))
        #expect(await world.cards() == ["two", "one"])

        world.disk.fill()
        #expect(await world.keyboard.eraseAll())
        #expect(world.files.isEmpty)
        #expect(await !world.look(.opened))
    }

    /// Catches a damaged note that makes Ezra read a copy again that the user has erased.
    @Test func aDamagedNoteOnlyOffers() async throws {
        let world = await ClipboardWorld.on()
        world.copy("one")
        await world.look(.opened)
        #expect(await world.keyboard.eraseAll())
        try Data("{".utf8).write(to: world.stateFile)
        await world.restartKeyboard()
        #expect(await !world.look(.opened))
        #expect(await world.keyboard.note == .lastCopy)
        #expect(await world.cards() == [])
        world.copy("two")
        #expect(await world.look(.opened), "after one look everything is as before")
        #expect(await world.cards() == ["two"])
    }

    /// iOS closes the files a few seconds after the iPhone was locked. Catches "off" or "empty" on the screen, and
    /// a history that is begun anew because the note could not be read.
    @Test func aLockedPhoneChangesNothing() async throws {
        let world = await ClipboardWorld.on()
        world.copy("one")
        await world.look(.opened)
        world.copy("two")
        let files = [world.stateFile] + world.files.map { world.directory.appending(path: $0) }
        func setPermissions(_ permissions: Int) throws {
            for file in files {
                try FileManager.default.setAttributes(
                    [.posixPermissions: permissions], ofItemAtPath: file.path)
            }
        }
        try setPermissions(0)
        await world.restartKeyboard()
        #expect(await world.keyboard.content(now: world.now) == .unreadable)
        #expect(await !world.look(.asked))
        try setPermissions(0o600)
        #expect(await world.cards() == ["one"])
        #expect(await world.look(.opened))
        #expect(await world.cards() == ["two", "one"])
    }

    /// A new iPhone gets the status from a backup, and neither the history nor the note. Catches a history that
    /// counts as erased there, and a note that says what is true only on the other iPhone.
    @Test func aNewPhoneStartsWithAnEmptyHistory() async throws {
        let world = await ClipboardWorld.on()
        world.copy("one")
        await world.look(.opened)
        let isLeftOut = try world.stateFile.deletingLastPathComponent()
            .resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
        #expect(isLeftOut == true)
        try FileManager.default.removeItem(at: world.stateFile.deletingLastPathComponent())
        try FileManager.default.removeItem(at: world.directory)
        await world.restartKeyboard()
        #expect(await world.cards() == [])
        #expect(await world.look(.opened))
        #expect(await world.cards() == ["one"])
    }

    /// The files as this version writes them. Catches a change that makes an update forget the history, or read a
    /// copy again that was erased.
    @Test func filesThatAreAlreadyOnAPhoneAreRead() async throws {
        let world = ClipboardWorld()
        let json = """
            {"isOn": true, "generation":
              {"milliseconds": 1778307100000, "id": "0F8FAD5B-D9CB-469F-A165-70867728950E"}}
            """
        let options = try JSONDecoder().decode(ClipboardOptions.self, from: Data(json.utf8))
        let recent = world.directory.appending(
            path: "1778307100000-0F8FAD5B-D9CB-469F-A165-70867728950E/recent")
        let file = "1778307150000-E621E1F8-C36C-495A-93FC-0C247A3E6E5F.txt"
        for folder in [recent, world.stateFile.deletingLastPathComponent()] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try Data("one".utf8).write(to: recent.appending(path: file))
        try Data(
            """
            {"generation": {"milliseconds": 1778307100000, "id": "0F8FAD5B-D9CB-469F-A165-70867728950E"},
             "change": 58, "isDone": true, "name": "\(file)", "fromALaterBuild": true}
            """.utf8
        ).write(to: world.stateFile)

        world.copy("one")
        await world.keyboard.follow(options)
        #expect(await world.cards() == ["one"])
        #expect(await !world.look(.opened))
        world.emptyClipboard()
        await world.look(.appeared)
        #expect(await world.cards() == [], "it still knows which file belongs to the copy")

        // That file says nothing about iOS, so nothing joins by itself before the user has opened the clipboard.
        #expect(await !readsByItself(world))
        #expect(await world.look(.opened))
        #expect(await readsByItself(world))
    }

    /// The note as the first build with a clipboard history knows it. Catches a new field that makes a keyboard that
    /// still runs after an update offer everything again.
    @Test func aKeyboardFromBeforeReadsTheNote() async throws {
        struct EarlierState: Decodable {
            let generation: ClipboardStamp?
            let change: Int?
            let isDone: Bool
            let name: String?
        }
        let world = await worldThatReadsByItself()
        let state = try JSONDecoder().decode(EarlierState.self, from: Data(contentsOf: world.stateFile))
        #expect(state.generation == world.published?.generation)
        #expect(state.change == world.change)
        #expect(state.isDone)
        #expect(state.name.map { world.files[0].hasSuffix($0) } == true)
    }

    // MARK: Two keyboards

    /// Another keyboard clears everything at the worst moment: after this one has checked that nobody did, and just
    /// before it writes. Catches a copy that is there after Clear all.
    @Test func aClearInTheMiddleOfASaveWins() async throws {
        let world = await ClipboardWorld.on()
        world.copy("one")
        await world.look(.opened)
        world.copy("two")
        let permit = try #require(await world.keyboard.begin(world.facts, on: .opened, now: world.now))
        let generation = try #require(world.published?.generation)
        let store = world.store
        let stateFile = world.stateFile
        let state = try String(contentsOf: stateFile, encoding: .utf8)
        let cleared = state.replacing("\"isDone\":false", with: "\"isDone\":true")
        #expect(cleared != state)
        // The two steps of `eraseAll`.
        world.disk.before(.write) {
            try? cleared.write(to: stateFile, atomically: true, encoding: .utf8)
            try? store.deleteAllRecent(in: generation)
        }
        await world.keyboard.finish(world.reading, permit, now: world.now)
        #expect(await world.cards() == [])
        #expect(world.files.isEmpty)
    }

    /// One keyboard saves while another clears everything, on real threads. Whichever is first, nothing may be
    /// left: either the text was there and was erased, or it came too late.
    @Test func aSaveAndAClearAtTheSameTimeLeaveNothing() async throws {
        let world = await ClipboardWorld.on()
        let first = world.keyboard
        let second = world.makeKeyboard()
        await second.follow(world.published)
        for round in 0..<300 {
            world.copy("copy \(round)")
            let permit = try #require(await first.begin(world.facts, on: .opened, now: world.now))
            let reading = world.reading
            let now = world.now
            async let saved = first.finish(reading, permit, now: now)
            async let isErased = second.eraseAll()
            _ = await (saved, isErased)
            #expect(world.files.isEmpty, "round \(round)")
        }
    }

    /// Two keyboards read the same copy. Catches two cards, or none.
    @Test func twoKeyboardsKeepOneCopy() async throws {
        let world = await ClipboardWorld.on()
        let second = world.makeKeyboard()
        await second.follow(world.published)
        world.copy("one")
        let first = try #require(await world.keyboard.begin(world.facts, on: .opened, now: world.now))
        #expect(await second.begin(world.facts, on: .opened, now: world.now) == nil, "somebody is at it")
        let tapped = try #require(await second.begin(world.facts, on: .asked, now: world.now))
        await world.keyboard.finish(world.reading, first, now: world.now)
        await second.finish(world.reading, tapped, now: world.now)
        #expect(await world.cards() == ["one"])
        #expect(world.files.count == 1)
    }

    // MARK: Everything together

    /// Copies, secrets, openings, taps, pins, crashes, the app's switch and its other choices, iOS's own setting, private
    /// fields, lost signals, restarts, two keyboards and time, in random order.
    @Test(arguments: 0..<8 as Range<UInt64>)
    func noSequenceBreaksAPromise(batch: UInt64) async throws {
        var total = ClipboardWalk.Totals()
        for seed in (batch * 10)..<(batch * 10 + 10) {
            let walk = await ClipboardWalk(seed: seed)
            for _ in 0..<120 { try await walk.step() }
            total.add(walk.totals)
        }
        #expect(total.kept > 20, "a walk that keeps nothing proves nothing")
        #expect(total.erased > 20)
        #expect(total.crashes > 10)
        #expect(total.dropped > 0, "some reads must end after the history was erased")
        #expect(total.byItself > 5)
        #expect(total.pinned > 5)
        #expect(total.pictures > 5)
        #expect(total.tappedPictures > 0)
    }
}
