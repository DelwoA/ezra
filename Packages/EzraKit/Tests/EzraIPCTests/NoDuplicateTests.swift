import Foundation
import Testing

@testable import EzraIPC

@Suite struct NoDuplicateTests {
    /// Crashes, repeats, lost signals, recordings that are cut off, other fields and time, in random order. Each dictation has its own
    /// text, so a repeated insertion is a repeated text. Words on their way to the keyboard are "Draft n", so an old
    /// one on screen, an inserted one and one that stays in the file can be told apart.
    ///
    /// The user never taps the chip in this test, because after a crash during an insertion the chip may
    /// repeat the text on purpose.
    @Test(arguments: 0..<8 as Range<UInt64>)
    func noSequenceInsertsAResultTwice(batch: UInt64) {
        var insertedAnything = false
        var showedAnything = false
        var insertedACutOne = false
        var sawOneStop = false
        var learnedAnything = false
        for seed in (batch * 40)..<(batch * 40 + 40) {
            var random = SplitMix(state: seed)
            let world = TwoProcesses(isHandoffEnabled: seed % 2 == 0)
            var trace: [Int] = []
            var dictation = 0
            var requests: [String: UUID] = [:]
            var cutTexts: Set<String> = []
            var putAside: Set<UUID> = []
            var privateTexts: Set<String> = []
            for _ in 0..<100 {
                let step = Int.random(in: 0..<28, using: &random)
                trace.append(step)
                let typed = world.document.count
                switch step {
                case 0: world.launchHost()
                case 1:
                    if Bool.random(using: &random) { world.host?.terminate(now: world.now) }
                    world.killHost()
                case 2: world.restartKeyboard()
                case 3: world.showKeyboard()
                case 4, 5: world.tapMic()
                case 6: world.readIntent()
                case 7, 8: world.runHost()
                case 9:
                    if let id = world.requestId {
                        world.host?.startedRecording(id, savesSound: nil, now: world.now)
                    }
                case 10, 11:
                    guard world.requestId != nil else { break }
                    dictation += 1
                    world.finishRecording(text: "Text \(dictation)")
                case 21, 22:
                    // The single steps seldom lead to a recording.
                    world.setSession(expiresAt: world.now + 900)
                    world.tapMic()
                    world.runHost()
                case 23, 24:
                    guard world.requestId != nil else { break }
                    dictation += 1
                    cutTexts.insert("Text \(dictation)")
                    world.cutOffRecording(text: "Text \(dictation)")
                case 12: world.refresh()
                case 13:
                    world.refresh(
                        crashingAt: Bool.random(using: &random) ? .beforeInserting : .afterInserting)
                case 14: world.losesSignals.toggle()
                case 15:
                    let ends = Int.random(in: 0..<4, using: &random) == 0
                    world.setSession(expiresAt: ends ? nil : world.now.addingTimeInterval(900))
                case 16: world.client.finish(now: world.now)
                case 17, 18:
                    guard let id = world.requestId else { break }
                    let words = "Draft \(requests.count + 1)"
                    requests[words] = id
                    world.say(Int.random(in: 0..<8, using: &random) == 0 ? nil : words)
                    // The signal arrives before anything else happens.
                    if Bool.random(using: &random) { world.refresh() }
                case 19: world.hideKeyboard()
                case 25, 26:
                    // Sound that goes on or has just ended.
                    if world.host?.status.phase == .preparing, let id = world.requestId {
                        world.host?.startedRecording(id, savesSound: nil, now: world.now)
                    }
                    world.hear()
                    if Bool.random(using: &random) { world.wait(1.6) }
                    world.refresh()
                case 27:
                    if world.client.stopped != nil, let id = world.requestId { putAside.insert(id) }
                    world.client.putAside(now: world.now)
                default:
                    world.wait([0.1, 0.5, 5, 700, 90_000].randomElement(using: &random)!)
                    if Int.random(in: 0..<4, using: &random) == 0 {
                        world.field = UUID()
                        world.isPrivateField.toggle()
                    }
                }

                if let words = world.client.words, !words.isEmpty {
                    showedAnything = true
                    #expect(
                        world.client.state.isInProgress || world.client.stopped != nil,
                        "seed \(seed), steps \(trace): words of a dictation that is over are on screen")
                    #expect(
                        requests[words] == world.requestId,
                        "seed \(seed), steps \(trace): old words are on screen")
                }
                let status = (try? world.keyboardStore.readStatus()) ?? nil
                #expect(
                    status?.words == nil || [.preparing, .recording].contains(status?.phase),
                    "seed \(seed), steps \(trace): words outlive their recording")
                #expect(
                    status?.wasCutOff == nil || [.transcribing, .ready].contains(status?.phase),
                    "seed \(seed), steps \(trace): a cut without a text")
                if world.client.state == .stopped {
                    sawOneStop = true
                    let loudness = (try? world.keyboardStore.readMeter())??.writtenAt ?? .distantPast
                    let time = world.now.timeIntervalSince(loudness)
                    #expect(time >= 1.5, "seed \(seed), steps \(trace): an alarm in a good dictation")
                }
                if world.document.count > typed {
                    let id = world.requestId
                    if world.isPrivateField { privateTexts.formUnion(world.document[typed...]) }
                    #expect(
                        id.map(putAside.contains) != true,
                        "seed \(seed), steps \(trace): a text that was put aside went in by itself")
                }
                if world.document.count > typed, let text = world.document.last, cutTexts.contains(text) {
                    insertedACutOne = true
                    let asked = (try? world.keyboardStore.readIntent())??.createdAt ?? .distantPast
                    #expect(
                        abs(world.now.timeIntervalSince(asked)) < 600,
                        "seed \(seed), steps \(trace): an old text went in by itself")
                }
            }
            #expect(!world.document.contains { $0.hasPrefix("Draft") }, "seed \(seed), steps \(trace)")
            expectLearningIsHarmless(in: world, privateTexts: privateTexts, "seed \(seed), steps \(trace)")
            learnedAnything = learnedAnything || !world.learned.isEmpty
            insertedAnything = insertedAnything || !world.document.isEmpty
            #expect(
                Set(world.document).count == world.document.count,
                "seed \(seed), steps \(trace), typed \(world.document)")
        }
        #expect(
            insertedAnything && showedAnything && insertedACutOne && sawOneStop && learnedAnything,
            "a test that never does it proves nothing")
    }

    /// Only what a keyboard has inserted counts, once, and nothing from a private field.
    private func expectLearningIsHarmless(
        in world: TwoProcesses, privateTexts: Set<String>, _ comment: Comment
    ) {
        #expect(Set(world.learned).count == world.learned.count, comment)
        #expect(Set(world.learned).isSubset(of: world.document), comment)
        #expect(privateTexts.isDisjoint(with: world.learned), comment)
    }

    /// The same for recordings that outlive the app: it dies at every point, also between the text and its recording,
    /// starts while its files are closed, fails, and cannot always delete. A recording that is transcribed twice gives
    /// the same text, so a repeated insertion is a repeated text again.
    @Test(arguments: 0..<4 as Range<UInt64>)
    func noSequenceInsertsASavedRecordingTwice(batch: UInt64) throws {
        var recovered = 0
        var learned = 0
        for seed in (batch * 25)..<(batch * 25 + 25) {
            var random = SplitMix(state: seed)
            let world = TwoProcesses(isHandoffEnabled: seed % 2 == 0)
            world.savesSound = true
            var trace: [Int] = []
            var thrownAway: Set<String> = []
            var privateTexts: Set<String> = []
            /// The keyboard has said that these are saved.
            var offered: Set<UUID> = []
            var putAside: Set<UUID> = []
            func text(_ id: UUID) -> String { "Text \(id)" }
            /// Until the user has the text or has thrown it away, or the day is over.
            func isStillSaved(_ id: UUID, in world: TwoProcesses) -> Bool {
                guard offered.contains(id), !world.document.contains(text(id)),
                    !thrownAway.contains(text(id))
                else { return false }
                let result = (try? world.keyboardStore.readResult(id)) ?? nil
                let sound = world.sounds.files[id]
                return sound.map { $0.expiresAt(now: world.now) > world.now } == true
                    || result?.isExpired(at: world.now) == false
            }
            func close(_ isClosed: Bool) {
                let folder = world.directory.appending(path: "ipc")
                let receipts =
                    (try? FileManager.default.contentsOfDirectory(atPath: folder.path + "/receipts"))
                for file in ["intent.json", "status.json"] + (receipts ?? []).map({ "receipts/" + $0 }) {
                    try? FileManager.default.setAttributes(
                        [.posixPermissions: isClosed ? 0 : 0o600],
                        ofItemAtPath: folder.appending(path: file).path)
                }
            }
            for _ in 0..<80 {
                let step = Int.random(in: 0..<22, using: &random)
                trace.append(step)
                let typed = world.document.count
                let id = world.requestId
                switch step {
                case 0, 1, 2:
                    world.setSession(expiresAt: world.now + 900)
                    if world.host == nil { world.launchHost() }
                    world.showKeyboard()
                    let holds = world.client.holdsDictation
                    let isRunning = world.client.state.isInProgress
                    let isSaved = id.map { isStillSaved($0, in: world) } ?? false
                    world.tapMic()
                    #expect(
                        !holds || world.requestId == id,
                        "seed \(seed), steps \(trace): the microphone replaced a dictation")
                    #expect(
                        !isSaved || world.requestId == id,
                        "seed \(seed), steps \(trace): the keyboard had said that it is saved")
                    guard !isRunning, world.requestId != id else { break }
                    world.runHost()
                    guard let id = world.requestId, world.host?.status.requestId == id else { break }
                    world.sounds.append(id, seconds: 3, at: world.now)
                    world.host?.startedRecording(id, savesSound: true, now: world.now)
                case 3, 4: world.killHost()
                case 5, 6: if case .recover = world.openApp() { recovered += 1 }
                case 7, 8:
                    guard let id else { break }
                    if world.host?.status.phase == .recording {
                        let wasCutOff = Bool.random(using: &random)
                        world.host?.startedTranscribing(id, wasCutOff: wasCutOff, now: world.now)
                        if Bool.random(using: &random) {
                            // iOS pauses the app, and the user goes on in another chat.
                            world.wait(5)
                            if world.refresh() == .soundWaiting { offered.insert(id) }
                            world.field = UUID()
                        }
                    }
                    guard world.host?.status.phase == .transcribing else { break }
                    if Bool.random(using: &random) {
                        world.host?.complete(id, text: text(id), now: world.now)
                    } else {
                        // It dies before the recording goes.
                        let status = try #require(try world.keyboardStore.readStatus())
                        let refuses = world.sounds.refusesToDelete
                        world.sounds.refusesToDelete = true
                        world.host?.complete(id, text: text(id), now: world.now)
                        world.sounds.refusesToDelete = refuses
                        try world.hostStore.writeStatus(status)
                        world.killHost()
                    }
                case 9: if let id { world.host?.fail(id, error: .engineFailed, now: world.now) }
                case 10: if let id { world.sounds.mark(id, wasTried: Bool.random(using: &random)) }
                case 11: world.sounds.refusesToDelete.toggle()
                case 12:
                    // iOS starts the app before the first unlock.
                    close(true)
                    world.killHost()
                    world.canRecord = false
                    world.launchHost()
                    world.killHost()
                    close(false)
                case 13:
                    _ = world.client.getText(now: world.now)
                    // Also if nothing may open the app, the user has asked for it.
                    if let id, world.client.stopped?.isPutAside == false { putAside.remove(id) }
                case 14:
                    guard let id, Int.random(in: 0..<3, using: &random) == 0 else { break }
                    if world.client.cancel(now: world.now) || world.client.throwAway(now: world.now) {
                        thrownAway.insert(text(id))
                    }
                case 15:
                    guard let id, Int.random(in: 0..<3, using: &random) == 0 else { break }
                    if world.host?.status.requestId == id {
                        _ = world.host?.throwAway(id, now: world.now)
                        thrownAway.insert(text(id))
                    }
                case 16: world.restartKeyboard()
                case 17:
                    world.refresh(
                        crashingAt: Bool.random(using: &random) ? .beforeInserting : .afterInserting)
                case 18: world.runHost()
                case 19:
                    world.hear()
                    if Bool.random(using: &random) { world.wait(1.6) }
                case 20:
                    if world.client.stopped != nil, let id { putAside.insert(id) }
                    world.client.putAside(now: world.now)
                default:
                    world.wait([0.5, 5, 700, 90_000].randomElement(using: &random)!)
                    if Int.random(in: 0..<4, using: &random) == 0 {
                        world.field = UUID()
                        world.isPrivateField.toggle()
                    }
                }
                let isGone = id.map { thrownAway.contains(text($0)) } ?? false
                if world.refresh() == .soundWaiting, let id = world.requestId { offered.insert(id) }
                guard world.document.count > typed else { continue }
                if world.isPrivateField { privateTexts.formUnion(world.document[typed...]) }
                #expect(!isGone, "seed \(seed), steps \(trace): what was thrown away came back")
                #expect(
                    id.map(putAside.contains) != true,
                    "seed \(seed), steps \(trace): a text that was put aside went in by itself")
            }
            #expect(
                Set(world.document).count == world.document.count,
                "seed \(seed), steps \(trace), typed \(world.document)")
            expectLearningIsHarmless(in: world, privateTexts: privateTexts, "seed \(seed), steps \(trace)")
            learned += world.learned.count
        }
        #expect(recovered > 20 && learned > 0, "a test that never does it proves nothing")
    }

    /// Several keyboards deliver and clean up the same results while the host deletes them. This runs on real
    /// threads, because the danger is in what happens between two file operations.
    @Test func racingKeyboardsInsertOnce() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "ipc-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let host = HostStore(directory: directory)

        for _ in 0..<60 {
            let id = UUID()
            let inserted = Counter()
            try KeyboardStore(directory: directory).writeIntent(
                IntentRecord(
                    requestId: id, seq: 1, desired: .record, createdAt: now, expiresAt: now))
            await withTaskGroup(of: Void.self) { group in
                for _ in 0..<4 {
                    group.addTask {
                        let store = KeyboardStore(directory: directory)
                        for _ in 0..<12 {
                            let folder = directory.appending(path: "private-\(UUID().uuidString)")
                            let field = UUID()
                            let client = DictationClient(
                                store: store, privateDirectory: folder, urlScheme: "test", post: { _ in })
                            try? RequestMemoryFile(requestId: id, field: field).write(in: folder)
                            let ready = DictationClient(
                                store: store, privateDirectory: folder, urlScheme: "test", post: { _ in })
                            client.appear(now: now)
                            ready.refresh(field: field, now: now) { _ in inserted.add() }
                        }
                    }
                }
                group.addTask {
                    try? host.writeResult(ResultRecord(requestId: id, text: "Hello", completedAt: now))
                    for _ in 0..<30 { try? host.deleteFinishedResults(now: now) }
                }
            }
            #expect(inserted.value <= 1)
        }
    }

    /// What the keyboard keeps for itself, written as another process would have left it.
    private struct RequestMemoryFile: Codable {
        var requestId: UUID
        var field: UUID
        var isFailureDismissed = false

        func write(in folder: URL) throws {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(self).write(to: folder.appending(path: "request.json"))
        }
    }
}
