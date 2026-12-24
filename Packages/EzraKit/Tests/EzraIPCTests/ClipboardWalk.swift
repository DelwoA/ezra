import Foundation
import Testing

@testable import EzraIPC

/// One random sequence of what the user, the app and two keyboards can do, with the promises that must hold after
/// each step:
///
/// - What an app marks as secret is never on the disk.
/// - A copy is read only when the user opens the clipboard and it is new, or taps for it. Nothing else puts text on
///   the disk.
/// - A text that iOS hands over after the history was erased is dropped.
/// - After a sweep by any process, nothing is over its time.
/// - A keyboard that follows the app shows a history that is on, whatever the other one does.
final class ClipboardWalk {
    struct Totals {
        var kept = 0
        var erased = 0
        var dropped = 0
        var crashes = 0

        mutating func add(_ other: Totals) {
            kept += other.kept
            erased += other.erased
            dropped += other.dropped
            crashes += other.crashes
        }
    }

    private struct Keyboard {
        var client: ClipboardClient
        let disk: TestDisk
        /// What it read in the status, and may follow only later.
        var heard: ClipboardOptions?
        var followed: ClipboardOptions?
    }

    /// iOS asks the user, who has not answered yet.
    private struct OpenRead {
        let keyboard: Int
        let permit: ClipboardClient.Permit
        let text: String?
        var mustBeDropped = false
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

    init(seed: UInt64) async {
        self.seed = seed
        random = SplitMix(state: seed)
        world.processes.changeClipboard(isOn: true)
        for index in 0..<2 {
            keyboards.append(newKeyboard())
            await follow(index)
        }
    }

    // MARK: Chance

    private func pick(_ count: Int) -> Int { Int.random(in: 0..<count, using: &random) }
    private func happens(oneIn count: Int) -> Bool { pick(count) == 0 }

    // MARK: Steps

    func step() async throws {
        let before = world.files
        let step = pick(25)
        trace.append(step)
        let index = pick(2)
        var isFinishing = false
        switch step {
        case 0, 1, 2: copy("text \(texts + 1)")
        case 3: if let text = world.copy?.text, !text.hasPrefix("hidden") { copy(text) }
        case 4: copy("hidden \(texts + 1)", types: ["public.utf8-plain-text", ClipboardWorld.secretType])
        case 5: world.emptyClipboard()
        case 6: await begin(happens(oneIn: 2) ? .appeared : .watched, with: index)
        case 7, 8, 9:
            isFinishing = true
            await begin(.opened, with: index)
            await finish(openReads.indices.last)
        case 10:
            isFinishing = true
            await begin(.asked, with: index)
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
            let isOn = !happens(oneIn: 4)
            try useTheApp { try world.change(isOn: isOn, $0, dying: $1) }
        case 18: try useTheApp { try world.visitApp($0, dying: $1) }
        case 19: keyboards[index].heard = world.published
        case 20: await follow(index)
        case 21: await clear(index)
        case 22:
            world.now += [1, 60, 6 * 3600, 25 * 3600][pick(4)]
            if happens(oneIn: 2) { world.eraser.sweep(now: world.now) } else { await sweep(index) }
            let isAnythingOver = world.files.contains {
                ClipboardName.dueDate(ofFile: URL(filePath: $0).lastPathComponent, now: world.now) == nil
            }
            expect(!isAnythingOver, "something is over its time")
        case 23: if happens(oneIn: 3) { await restartPhone() }
        default: break
        }
        let after = world.files
        totals.erased += Set(before).subtracting(after).count
        // A crash can leave a hidden folder, with the same files under another name.
        let new = Set(after).subtracting(before).filter { !$0.hasPrefix(".") }
        expect(isFinishing || new.isEmpty, "text appeared without a read")
        totals.kept += new.count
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

    private func copy(_ text: String, types: [String] = ["public.utf8-plain-text"]) {
        texts += 1
        world.copy(text, types: types)
        isUnread = true
    }

    private func newKeyboard() -> Keyboard {
        let disk = TestDisk()
        return Keyboard(client: world.makeKeyboard(disk), disk: disk, heard: world.published)
    }

    private func begin(_ occasion: ClipboardClient.Occasion, with index: Int) async {
        guard let permit = await keyboards[index].client.begin(world.facts, on: occasion, now: world.now)
        else { return }
        expect(
            occasion == .asked || occasion == .opened && isUnread,
            "read without a tap, or for the second time")
        expect(world.copy?.types.contains(ClipboardWorld.secretType) == false, "a secret was read")
        isUnread = false
        world.isRefused = happens(oneIn: 6)
        openReads.append(OpenRead(keyboard: index, permit: permit, text: world.reading.text))
    }

    private func finish(_ index: Int?) async {
        guard let index else { return }
        let read = openReads.remove(at: index)
        let before = world.files
        await keyboards[read.keyboard].client.finish(
            PasteboardReading(change: world.change, text: read.text, seconds: 0.1), read.permit,
            now: world.now)
        guard read.mustBeDropped else { return }
        totals.dropped += 1
        expect(Set(world.files).isSubset(of: before), "text was kept after the history was erased")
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
        keyboards[index].disk.crash(after: pick(9))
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
        expect(!world.files.contains { $0.hasPrefix(generation.name) }, "Clear all has left something")
    }

    private func sweep(_ index: Int) async {
        await keyboards[index].client.sweep(now: world.now)
    }
}
