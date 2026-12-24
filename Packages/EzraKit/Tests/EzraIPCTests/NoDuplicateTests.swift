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
        for seed in (batch * 40)..<(batch * 40 + 40) {
            var random = SplitMix(state: seed)
            let world = TwoProcesses(isHandoffEnabled: seed % 2 == 0)
            var trace: [Int] = []
            var dictation = 0
            var requests: [String: UUID] = [:]
            var cutTexts: Set<String> = []
            for _ in 0..<100 {
                let step = Int.random(in: 0..<25, using: &random)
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
                case 9: if let id = world.requestId { world.host?.startedRecording(id, now: world.now) }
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
                default:
                    world.wait([0.1, 0.5, 5, 700, 90_000].randomElement(using: &random)!)
                    if Int.random(in: 0..<4, using: &random) == 0 { world.field = UUID() }
                }

                if let words = world.client.words, !words.isEmpty {
                    showedAnything = true
                    #expect(
                        world.client.state.isInProgress && requests[words] == world.requestId,
                        "seed \(seed), steps \(trace): old words are on screen")
                }
                let status = (try? world.keyboardStore.readStatus()) ?? nil
                #expect(
                    status?.words == nil || [.preparing, .recording].contains(status?.phase),
                    "seed \(seed), steps \(trace): words outlive their recording")
                #expect(
                    status?.wasCutOff == nil || [.transcribing, .ready].contains(status?.phase),
                    "seed \(seed), steps \(trace): a cut without a text")
                if world.document.count > typed, let text = world.document.last, cutTexts.contains(text) {
                    insertedACutOne = true
                    let asked = (try? world.keyboardStore.readIntent())??.createdAt ?? .distantPast
                    #expect(
                        abs(world.now.timeIntervalSince(asked)) < 600,
                        "seed \(seed), steps \(trace): an old text went in by itself")
                }
            }
            #expect(!world.document.contains { $0.hasPrefix("Draft") }, "seed \(seed), steps \(trace)")
            insertedAnything = insertedAnything || !world.document.isEmpty
            #expect(
                Set(world.document).count == world.document.count,
                "seed \(seed), steps \(trace), typed \(world.document)")
        }
        #expect(
            insertedAnything && showedAnything && insertedACutOne, "a test that never does it proves nothing")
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
