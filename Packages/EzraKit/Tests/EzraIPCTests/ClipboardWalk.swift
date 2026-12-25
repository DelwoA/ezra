import Foundation
import Testing

@testable import EzraIPC

/// One random sequence of what the user, the app and two keyboards can do, with the promises that must hold after
/// each step:
///
/// - What an app marks as secret is never on the disk.
/// - Without a tap, a copy is read at most once. The keyboard reads it by itself only after a quick first read of a
///   foreign copy, not after iOS has asked since, and not if it met the copy in a private field. Nothing else puts text
///   on the disk.
/// - A text that iOS hands over after the history was erased is dropped.
/// - What was on iOS's clipboard at a Clear all in the app joins a later history only after a tap, also if the user has
///   switched it off and on since.
/// - A picture that a keyboard has put on iOS's clipboard is never read.
/// - After a sweep by any process, nothing is over the time that this process knows.
/// - A pinned copy goes only when the user unpins, deletes or clears it, and is never there twice.
/// - A keyboard that follows the app shows a history that is on, whatever the other one does.
final class ClipboardWalk {
    struct Totals {
        var kept = 0
        var erased = 0
        var dropped = 0
        var crashes = 0
        var byItself = 0
        var pinned = 0
        var pictures = 0
        var tappedPictures = 0

        mutating func add(_ other: Totals) {
            kept += other.kept
            erased += other.erased
            dropped += other.dropped
            crashes += other.crashes
            byItself += other.byItself
            pinned += other.pinned
            pictures += other.pictures
            tappedPictures += other.tappedPictures
        }
    }

    private struct Keyboard {
        var client: ClipboardClient
        let disk: TestDisk
        /// What it read in the status, and may follow only later.
        var heard: ClipboardOptions?
        var followed: ClipboardOptions?
    }

    /// The answer of iOS, or of the user whom it asks, has not come yet.
    private struct OpenRead {
        let keyboard: Int
        let permit: ClipboardClient.Permit
        let change: Int
        let content: PasteboardReading.Content?
        let seconds: TimeInterval
        /// Whether this read shows that iOS does not ask, if nothing comes in between.
        let isProof: Bool
        /// Whether that was known when it began.
        let wasProven: Bool
        var mustBeDropped = false
    }

    /// A file of the history, wherever it is.
    private struct File: Hashable {
        let generation: String
        let place: String
        let name: String
        var isPinned: Bool { place == "pinned" }
        /// The same when the copy moves.
        var copy: String { "\(generation)/\(ClipboardName(fileName: name)?.stamp.id.uuidString ?? name)" }

        init(_ path: String) {
            let parts = path.split(separator: "/", maxSplits: 2).map(String.init)
            (generation, place, name) = (parts[0], parts[1], parts[2])
        }
    }

    private(set) var totals = Totals()
    private let world = ClipboardWorld()
    private var random: SplitMix
    private let seed: UInt64
    private var trace: [Int] = []
    private var keyboards: [Keyboard] = []
    private var openReads: [OpenRead] = []
    private var texts = 0
    /// Whether no read of the copy on iOS's clipboard has begun.
    private var isUnread = false
    private var isOwnCopy = false
    /// How many copies there had been when the user last cleared the history in the app, for each history since.
    private var textsAtClear: [ClipboardStamp: Int] = [:]
    private var wasMetInPrivateField = false
    /// What the user has chosen in Settings: whether iOS asks before Ezra reads a foreign copy.
    private var asks = true
    /// Whether the user has allowed the copy on iOS's clipboard. iOS then does not ask again for it.
    private var isAllowed = false
    /// Whether the keyboards may know that iOS does not ask.
    private var isProven = false

    init(seed: UInt64) async {
        self.seed = seed
        random = SplitMix(state: seed)
        asks = happens(oneIn: 2)
        world.processes.changeClipboard(isOn: true)
        for index in 0..<2 {
            keyboards.append(newKeyboard())
            await follow(index)
        }
    }

    // MARK: Chance

    private func pick(_ count: Int) -> Int { Int.random(in: 0..<count, using: &random) }
    private func happens(oneIn count: Int) -> Bool { pick(count) == 0 }

    private var files: Set<File> { Set(world.files.map(File.init)) }

    // MARK: Steps

    func step() async throws {
        let before = files
        let step = pick(38)
        trace.append(step)
        let index = pick(2)
        var isFinishing = false
        var isUnpinning = false
        switch step {
        case 0, 1, 2: copy("text \(texts + 1)")
        case 3: if let text = world.copy?.text, !text.hasPrefix("hidden") { copy(text) }
        case 4:
            if happens(oneIn: 3) {
                copyPicture("hidden \(texts + 1)", types: ["public.png", ClipboardWorld.secretType])
            } else {
                copy("hidden \(texts + 1)", types: ["public.utf8-plain-text", ClipboardWorld.secretType])
            }
        case 5: world.emptyClipboard()
        case 6: await begin(happens(oneIn: 2) ? .appeared : .watched, with: index)
        case 7, 8, 9, 10:
            isFinishing = true
            if step == 7 { copy("text \(texts + 1)") }
            await begin(step == 10 ? .asked : .opened, with: index)
            await finish(openReads.indices.last)
        case 11, 24: await begin(happens(oneIn: 2) ? .opened : .asked, with: index)
        case 12:
            isFinishing = true
            await finish(openReads.isEmpty ? nil : pick(openReads.count))
        case 13, 14:
            isFinishing = true
            await crash(index)
        case 15:
            // The signal arrives, as it mostly does.
            for index in keyboards.indices {
                keyboards[index].heard = world.published
                await follow(index)
            }
        case 16: await restart(index)
        case 17:
            guard try chooseInApp(isOn: !happens(oneIn: 4)) else { break }
            if happens(oneIn: 3) {
                try chooseInApp(isOn: false)
                try chooseInApp(isOn: true)
            }
            // Mostly the user goes straight back to the keyboard.
            guard !happens(oneIn: 3) else { break }
            await restart(index)
            await begin([.appeared, .watched, .opened][pick(3)], with: index)
        case 18: try useTheApp { try world.visitApp($0, dying: $1) }
        case 19: keyboards[index].heard = world.published
        case 20: await follow(index)
        case 21: await clear(index)
        case 22:
            world.now += [1, 60, 6 * 3600, 25 * 3600][pick(4)]
            await sweep(happens(oneIn: 2) ? nil : index)
        case 23: if happens(oneIn: 3) { await restartPhone() }
        case 25, 26, 27, 28:
            isFinishing = true
            if step != 25 { copy("text \(texts + 1)") }
            await begin(happens(oneIn: 2) ? .appeared : .watched, with: index)
            await finish(openReads.indices.last)
        case 29: copy("text \(texts + 1)", inApp: true)
        case 30: asks.toggle()
        case 31, 32:
            isUnpinning = true
            await movePin(index)
        case 33:
            isUnpinning = true
            if let card = await card(of: index) { _ = await keyboards[index].client.delete(card.id) }
        case 34:
            let lifetime = ClipboardOptions.Lifetime.allCases[pick(3)]
            try useTheApp { try world.choose(layout: .list, lifetime: lifetime, $0, dying: $1) }
        case 35:
            isFinishing = true
            // Now and then the same one again.
            copyPicture("picture \(texts + (happens(oneIn: 3) ? 0 : 1))")
            await begin([.watched, .opened, .asked][pick(3)], with: index)
            await finish(openReads.indices.last)
        case 36: copyPicture("picture \(texts + 1)")
        case 37: await tapPicture(index)
        default: break
        }
        let after = files
        let copies = after.map(\.copy)
        expect(Set(copies).count == copies.count, "a copy is there twice")
        totals.erased += Set(before.map(\.copy)).subtracting(copies).count
        // A crash can leave a hidden folder, with the same files under another name.
        let new = Set(copies).subtracting(before.map(\.copy)).filter { !$0.hasPrefix(".") }
        expect(isFinishing || new.isEmpty, "text appeared without a read")
        totals.kept += new.count
        totals.pictures += new.count { copy in
            after.contains { $0.copy == copy && $0.name.hasSuffix(".image") }
        }
        if let current = world.processes.options.clipboard, current.isOn, !isUnpinning {
            let lost = before.subtracting(after)
                .contains { $0.isPinned && $0.generation == current.generation.name }
            expect(!lost, "a pinned copy is gone")
        }
        expect(!world.textsOnDisk.contains { $0.hasPrefix("hidden") }, "a secret is on the disk")
        for keyboard in keyboards where keyboard.followed == world.processes.options.clipboard {
            guard keyboard.followed?.isOn == true else { continue }
            let content = await keyboard.client.content(now: world.now)
            expect(content != .off, "the history is on, and the keyboard says off")
        }
    }

    /// Never shows a text, not even a made-up one.
    private func expect(_ isTrue: Bool, _ promise: Comment) {
        #expect(isTrue, "\(promise): seed \(seed), steps \(trace)")
    }

    private func copy(_ text: String, types: [String] = ["public.utf8-plain-text"], inApp: Bool = false) {
        texts += 1
        if inApp { world.copyInApp(text) } else { world.copy(text, types: types) }
        isUnread = true
        isOwnCopy = inApp
        isAllowed = false
        wasMetInPrivateField = false
    }

    private func copyPicture(_ bytes: String, types: [String] = ["public.heic", "public.jpeg"]) {
        texts += 1
        world.copyPicture(bytes, types: types)
        isUnread = true
        isOwnCopy = false
        isAllowed = false
        wasMetInPrivateField = false
    }

    /// The user taps a picture to paste it. It takes the place of what was on iOS's clipboard.
    private func tapPicture(_ index: Int) async {
        guard let card = await card(of: index), card.content == .picture else { return }
        guard let picture = await keyboards[index].client.picture(card.id) else {
            return expect(false, "a card without its picture")
        }
        totals.tappedPictures += 1
        _ = world.put(picture)
    }

    private func newKeyboard() -> Keyboard {
        let disk = TestDisk()
        return Keyboard(client: world.makeKeyboard(disk), disk: disk, heard: world.published)
    }

    private func begin(_ occasion: ClipboardClient.Occasion, with index: Int) async {
        let isByItself = occasion == .appeared || occasion == .watched
        world.isFieldPrivate = happens(oneIn: 5)
        let permit = await keyboards[index].client.begin(
            world.facts, on: occasion, around: world.surroundings, now: world.now)
        defer {
            // A keyboard that has just heard of "off" does not look. And during a read by another one, nobody knows
            // whether iOS asks.
            if isByItself, world.isFieldPrivate, openReads.isEmpty,
                keyboards[index].followed == world.processes.options.clipboard
            {
                wasMetInPrivateField = true
            }
        }
        guard let permit else { return }
        expect(
            world.copy?.types.contains(PasteboardFacts.ownMark) == false, "the keyboard read its own picture")
        expect(occasion == .asked || isUnread, "read for the second time without a tap")
        expect(
            occasion == .asked || texts > textsAtClear[permit.generation] ?? -1,
            "read without a tap, although the user had cleared everything")
        if isByItself {
            totals.byItself += 1
            expect(isProven, "read by itself, and iOS may ask")
            expect(!world.isFieldPrivate && !wasMetInPrivateField, "read by itself in a private field")
        }
        expect(world.copy?.types.contains(ClipboardWorld.secretType) == false, "a secret was read")
        let isQuestion = asks && !isOwnCopy && !isAllowed
        world.isRefused = isQuestion && happens(oneIn: 3)
        if isQuestion, !world.isRefused { isAllowed = true }
        openReads.append(
            OpenRead(
                keyboard: index, permit: permit, change: world.change, content: world.reading.content,
                seconds: isQuestion ? 2 : 0.02, isProof: isUnread && !isOwnCopy, wasProven: isProven))
        isUnread = false
    }

    private func finish(_ index: Int?) async {
        guard let index else { return }
        let read = openReads.remove(at: index)
        let before = files
        let isNew = await keyboards[read.keyboard].client.finish(
            PasteboardReading(change: world.change, content: read.content, seconds: read.seconds),
            read.permit,
            now: world.now)
        let hasCrashed = keyboards[read.keyboard].disk.hasCrashed
        if read.seconds < 0.5 {
            isProven = isProven || read.wasProven || read.isProof
        } else if !hasCrashed {
            isProven = false
        }
        let new = files.filter { file in !before.contains { $0.copy == file.copy } }
        // While iOS asked, the time of the copy may have passed. Then there is a file until the next sweep, and no card.
        let lifetime = keyboards[read.keyboard].followed?.lifetime ?? .longest
        let hasNewCard = new.contains {
            ClipboardName.dueDate(ofFile: $0.name, lifetime: lifetime, now: world.now) != nil
        }
        expect(hasCrashed || isNew == hasNewCard, "the keyboard must know whether there is a new card")
        guard read.mustBeDropped else { return }
        totals.dropped += 1
        expect(new.isEmpty, "text was kept after the history was erased")
    }

    /// The app or a keyboard erases what is over its time. The app always knows the choice here. A keyboard knows the
    /// one that it follows.
    private func sweep(_ index: Int?) async {
        let choice = index.map { keyboards[$0].followed } ?? world.processes.options.clipboard
        let lifetime = choice?.lifetime ?? .longest
        if let index {
            await keyboards[index].client.sweep(now: world.now)
        } else {
            world.eraser.sweep(lifetime: lifetime, now: world.now)
        }
        let isAnythingOver = files.contains {
            !$0.isPinned && ClipboardName.dueDate(ofFile: $0.name, lifetime: lifetime, now: world.now) == nil
        }
        expect(!isAnythingOver, "something is over its time")
    }

    private func card(of index: Int) async -> ClipboardItem? {
        guard case .items(let cards) = await keyboards[index].client.content(now: world.now), !cards.isEmpty
        else { return nil }
        return cards[pick(cards.count)]
    }

    /// The user pins or unpins a card, and now and then the keyboard dies meanwhile.
    private func movePin(_ index: Int) async {
        guard let card = await card(of: index) else { return }
        let isDying = happens(oneIn: 3)
        if isDying { keyboards[index].disk.crash(after: pick(3)) }
        let client = keyboards[index].client
        let answer =
            card.isPinned
            ? await client.unpin(card.id, now: world.now) : await client.pin(card.id, now: world.now)
        let places = files.filter { $0.name.contains(card.id) }.map(\.isPinned)
        if answer == .done {
            totals.pinned += 1
            expect(places == [!card.isPinned], "the card did not move")
        } else {
            expect(places == [card.isPinned], "a pin that has failed must change nothing")
        }
        guard isDying else { return }
        if keyboards[index].disk.hasCrashed { totals.crashes += 1 }
        await restart(index)
    }

    private func dropReads(where isErased: (ClipboardStamp) -> Bool) {
        for index in openReads.indices where isErased(openReads[index].permit.generation) {
            openReads[index].mustBeDropped = true
        }
    }

    private func follow(_ index: Int) async {
        let options = keyboards[index].heard
        await keyboards[index].client.follow(options)
        keyboards[index].followed = options
        if let options { dropReads { $0 < options.generation } }
    }

    /// The keyboard dies somewhere in the middle, and a new one comes.
    private func crash(_ index: Int) async {
        keyboards[index].disk.crash(after: pick(12))
        switch pick(5) {
        case 0, 1:
            await begin(.opened, with: index)
            await finish(openReads.lastIndex { $0.keyboard == index })
        case 2:
            await begin(.asked, with: index)
            await finish(openReads.lastIndex { $0.keyboard == index })
        case 3: _ = await keyboards[index].client.eraseAll()
        default: await keyboards[index].client.follow(keyboards[index].heard)
        }
        if keyboards[index].disk.hasCrashed { totals.crashes += 1 }
        await restart(index)
    }

    private func restart(_ index: Int) async {
        openReads.removeAll { $0.keyboard == index }
        keyboards[index] = newKeyboard()
        await follow(index)
    }

    private func restartPhone() async {
        await world.restartPhone()
        for index in keyboards.indices { await restart(index) }
    }

    /// The user switches the history on or off in the app, or clears it if it is on already. Returns whether it was
    /// cleared.
    @discardableResult
    private func chooseInApp(isOn: Bool) throws -> Bool {
        let old = world.processes.options.clipboard
        let isClearing = isOn && old?.isOn == true
        try useTheApp { disk, crash in
            defer {
                if let new = world.processes.options.clipboard?.generation, new != old?.generation {
                    textsAtClear[new] = isClearing ? texts : old.flatMap { textsAtClear[$0.generation] }
                }
            }
            return isClearing
                ? try world.clearInApp(disk, dying: crash)
                : try world.change(isOn: isOn, disk, dying: crash)
        }
        return isClearing
    }

    /// The user changes the history in the app, or only opens it. Now and then the status cannot be written, or the
    /// app ends somewhere in the middle. Then the user opens it again, at once or later. iOS may have lost what the app
    /// had saved last.
    private func useTheApp(_ run: (TestDisk, ClipboardWorld.AppCrash?) throws -> Bool) throws {
        let saved = world.processes.options.clipboard
        let isLost = happens(oneIn: 5)
        let disk = TestDisk()
        if happens(oneIn: 5) { disk.crash(after: pick(3)) }
        let crash = happens(oneIn: 5) ? ClipboardWorld.AppCrash.allCases[pick(3)] : nil
        var isDone = false
        var hasEnded = false
        do {
            isDone = isLost ? try world.withoutStatus { try run(disk, crash) } : try run(disk, crash)
            hasEnded = disk.hasCrashed
        } catch is TestDisk.Crash {
            hasEnded = true
        }
        expect(isDone == !(isLost || hasEnded), "the app must know whether something is left to do")
        guard hasEnded else { return expectOnlyWhatCounts() }
        totals.crashes += 1
        world.processes.startHost()
        guard happens(oneIn: 2) else { return }
        if !isLost, happens(oneIn: 2) { world.processes.options.clipboard = saved }
        let isFinished = try world.visitApp()
        expect(isFinished, "the next visit must finish")
        expectOnlyWhatCounts()
    }

    /// The app has erased everything that is not the current history.
    private func expectOnlyWhatCounts() {
        let choice = world.processes.options.clipboard
        let current = choice?.isOn == true ? choice?.generation : nil
        dropReads { $0 != current }
        let isAnythingLeft = world.files.contains { !$0.hasPrefix(current?.name ?? "none") }
        expect(!isAnythingLeft, "an old generation is still there")
    }

    private func clear(_ index: Int) async {
        let generation = keyboards[index].followed?.generation
        guard await keyboards[index].client.eraseAll(), let generation else { return }
        dropReads { $0 == generation }
        expect(
            !files.contains { $0.generation == generation.name && !$0.isPinned },
            "Clear all has left something")
    }
}
