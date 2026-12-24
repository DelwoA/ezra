import Foundation
import Testing

@testable import EzraIPC

/// Each test gets its own IPC folder with a host and a keyboard, as two processes would see it.
@Suite final class StoreTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "ipc-\(UUID().uuidString)")
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000.123)
    private var host: HostStore { HostStore(directory: directory) }
    private var keyboard: KeyboardStore { KeyboardStore(directory: directory) }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    private func result(_ id: UUID = UUID(), text: String = "Hello", age: TimeInterval = 0) -> ResultRecord {
        ResultRecord(requestId: id, text: text, completedAt: now.addingTimeInterval(-age))
    }

    // MARK: Round trips between the two sides

    @Test func nothingIsThereAtFirst() throws {
        #expect(try host.readIntent() == nil)
        #expect(try host.readKeyboardSeen() == nil)
        #expect(try keyboard.readStatus() == nil)
        #expect(try keyboard.readResult(UUID()) == nil)
        #expect(try keyboard.readReceipt(UUID()) == nil)
        try host.deleteFinishedResults(now: now)
        try keyboard.deleteOrphanedReceipts()
    }

    @Test func hostReadsTheLatestIntent() throws {
        let start = IntentRecord(
            requestId: UUID(), seq: 1, desired: .record, createdAt: now,
            expiresAt: now.addingTimeInterval(2))
        let finish = IntentRecord(
            requestId: start.requestId, seq: 2, desired: .finish, createdAt: now,
            expiresAt: now.addingTimeInterval(2))
        try keyboard.writeIntent(start)
        #expect(try host.readIntent() == start)
        try keyboard.writeIntent(finish)
        #expect(try host.readIntent() == finish)
    }

    @Test func keyboardReadsStatusAndResult() throws {
        let status = StatusRecord(
            hostLaunchId: UUID(), updatedAt: now, requestId: UUID(), ackedSeq: 3, phase: .failed,
            setup: .needsModel, sessionExpiresAt: now, hapticsEnabled: false, error: .modelMissing)
        try host.writeStatus(status)
        #expect(try keyboard.readStatus() == status)

        let result = result(text: "Zeile eins\n\"quoted\" 👩‍💻")
        try host.writeResult(result)
        #expect(try keyboard.readResult(result.requestId) == result)
    }

    @Test func hostSeesWhenTheKeyboardLastRan() throws {
        try keyboard.writeSeen(at: now)
        #expect(try host.readKeyboardSeen()?.lastSeenAt == now)
    }

    // MARK: Receipts

    @Test func onlyTheFirstClaimSucceeds() throws {
        let id = UUID()
        #expect(try keyboard.claim(id, at: now))
        #expect(try !keyboard.claim(id, at: now.addingTimeInterval(5)))
        #expect(try keyboard.readReceipt(id) == ReceiptRecord(requestId: id, claimedAt: now))
    }

    @Test func oneClaimWinsWhenManyRace() async throws {
        let id = UUID()
        let keyboard = keyboard
        let now = now
        let wins = try await withThrowingTaskGroup(of: Bool.self) { group in
            for _ in 0..<50 { group.addTask { try keyboard.claim(id, at: now) } }
            return try await group.reduce(0) { $0 + ($1 ? 1 : 0) }
        }
        #expect(wins == 1)
        let files = try FileManager.default.contentsOfDirectory(
            atPath: directory.appending(path: "receipts").path)
        #expect(files == ["\(id.uuidString).json"], "losing claims must not leave temporary files")
    }

    @Test func deliveryKeepsTheClaimTime() throws {
        let id = UUID()
        _ = try keyboard.claim(id, at: now)
        let later = now.addingTimeInterval(1)
        try keyboard.markDelivered(id, at: later)
        #expect(
            try keyboard.readReceipt(id) == ReceiptRecord(requestId: id, claimedAt: now, deliveredAt: later))
        #expect(try !keyboard.claim(id, at: later), "a delivered result can never be claimed again")
    }

    // MARK: Cleaning up

    @Test func hostDeletesDeliveredAndExpiredResultsOnly() throws {
        let fresh = result()
        let claimed = result()
        let delivered = result()
        let expired = result(age: ResultRecord.lifetime)
        for record in [fresh, claimed, delivered, expired] { try host.writeResult(record) }
        _ = try keyboard.claim(claimed.requestId, at: now)
        try keyboard.markDelivered(delivered.requestId, at: now)

        try host.deleteFinishedResults(now: now)

        #expect(try keyboard.readResult(fresh.requestId) == fresh)
        #expect(try keyboard.readResult(claimed.requestId) == claimed, "the user may still want to insert it")
        #expect(try keyboard.readResult(delivered.requestId) == nil)
        #expect(try keyboard.readResult(expired.requestId) == nil)
    }

    @Test func aReceiptOutlivesItsResult() throws {
        let kept = result()
        let gone = UUID()
        try host.writeResult(kept)
        try keyboard.markDelivered(kept.requestId, at: now)
        try keyboard.markDelivered(gone, at: now)

        try keyboard.deleteOrphanedReceipts()

        #expect(try keyboard.readReceipt(kept.requestId) != nil)
        #expect(try keyboard.readReceipt(gone) == nil)
    }

    @Test func cleaningUpKeepsAReceiptThatIsJustBeingWritten() throws {
        let id = UUID()
        try keyboard.deleteOrphanedReceipts {
            // Another keyboard process inserts a new result while this one cleans up.
            try host.writeResult(result(id))
            #expect(try keyboard.claim(id, at: now))
        }
        #expect(try !keyboard.claim(id, at: now), "a second claim would insert the text again")
    }

    // MARK: Files from other versions, and damaged files

    @Test func anUnknownVersionIsIgnored() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // The other fields are missing on purpose: a newer version may not have them.
        try Data(#"{"v": 2}"#.utf8).write(to: directory.appending(path: "intent.json"))
        #expect(try host.readIntent() == nil)
    }

    /// Earlier builds also wrote `mode` and `defaultMode`. After an update their files are still there, and the
    /// first dictation must not fail because of them.
    @Test func filesWithFieldsThatWereRemovedAreStillRead() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let id = try #require(UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F"))
        try Data(
            #"""
            {"v": 1, "requestId": "E621E1F8-C36C-495A-93FC-0C247A3E6E5F", "seq": 7, "desired": "record",
             "mode": "dictation", "createdAt": 800000000, "expiresAt": 800000002}
            """#.utf8
        ).write(to: directory.appending(path: "intent.json"))
        try Data(
            #"""
            {"v": 1, "hostLaunchId": "0F8FAD5B-D9CB-469F-A165-70867728950E", "updatedAt": 800000000,
             "requestId": "E621E1F8-C36C-495A-93FC-0C247A3E6E5F", "ackedSeq": 7, "phase": "ready",
             "setup": "ready", "canRecord": true, "hapticsEnabled": false, "defaultMode": "prompt",
             "hapticStrength": "crisp", "appearance": "light"}
            """#.utf8
        ).write(to: directory.appending(path: "status.json"))

        let created = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let intent = try #require(try host.readIntent())
        #expect(
            intent
                == IntentRecord(
                    requestId: id, seq: 7, desired: .record, createdAt: created, expiresAt: created + 2))
        let status = try #require(try keyboard.readStatus())
        #expect(status.acknowledges(intent))
        #expect(status.words == nil && status.wasCutOff == nil, "fields that were added later")
        #expect(status.setup == .ready)
        #expect(!status.hapticsEnabled)
        #expect(status.hapticStrength == .crisp)
        #expect(status.clipboard == nil)
    }

    /// An update can come while a text waits.
    @Test func aResultWithoutKeepUntilExpiresAsItAlwaysDid() throws {
        let id = try #require(UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F"))
        let url = directory.appending(path: "results/\(id.uuidString).json")
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(
            #"""
            {"v": 1, "requestId": "E621E1F8-C36C-495A-93FC-0C247A3E6E5F", "text": "Hi", "completedAt": 800000000}
            """#.utf8
        ).write(to: url)
        let result = try #require(try keyboard.readResult(id))
        let completed = Date(timeIntervalSinceReferenceDate: 800_000_000)
        #expect(result == ResultRecord(requestId: id, text: "Hi", completedAt: completed))
        #expect(!result.isExpired(at: completed + 599) && result.isExpired(at: completed + 600))
    }

    @Test func aResultFromAnotherVersionIsDeleted() throws {
        let id = UUID()
        let url = directory.appending(path: "results/\(id.uuidString).json")
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"v": 2}"#.utf8).write(to: url)
        try host.deleteFinishedResults(now: now)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func aDamagedResultDoesNotKeepTheOthers() throws {
        let damaged = directory.appending(path: "results/\(UUID().uuidString).json")
        let expired = (0..<5).map { _ in result(age: ResultRecord.lifetime) }
        for record in expired { try host.writeResult(record) }
        try Data("{".utf8).write(to: damaged)
        let fresh = result()
        try host.writeResult(fresh)

        try host.deleteFinishedResults(now: now)

        #expect(!FileManager.default.fileExists(atPath: damaged.path))
        for record in expired { #expect(try keyboard.readResult(record.requestId) == nil) }
        #expect(try keyboard.readResult(fresh.requestId) == fresh)
    }

    @Test func aRelaunchDeletesTextThatWasStillBeingWritten() throws {
        let fresh = result()
        try host.writeResult(fresh)
        let unfinished = directory.appending(path: "results/.\(UUID().uuidString).tmp")
        try Data("dictated words".utf8).write(to: unfinished)

        _ = HostSession(store: host, sounds: TestSounds(), now: now, post: { _ in })

        #expect(!FileManager.default.fileExists(atPath: unfinished.path))
        #expect(try keyboard.readResult(fresh.requestId) == fresh)
    }

    /// The status can hold dictated words too. This is what a crash between the two steps of its write leaves.
    @Test func aRelaunchReplacesAStatusThatWasStillBeingWritten() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("dictated words".utf8).write(to: IPCFiles(root: directory).unfinishedStatus)

        _ = HostSession(store: host, sounds: TestSounds(), now: now, post: { _ in })

        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(files == ["status.json"])
    }

    @Test func aStatusThatCannotBeWrittenLeavesNothingBehind() throws {
        // A folder in the place of the file lets the first step of the write succeed, and not the second.
        try FileManager.default.createDirectory(
            at: directory.appending(path: "status.json"), withIntermediateDirectories: true)
        #expect(throws: POSIXError.self) {
            try host.writeStatus(StatusRecord(hostLaunchId: UUID(), updatedAt: now, setup: .ready))
        }
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(files == ["status.json"])
    }

    /// A copy in a backup would outlive every rule for dictated text.
    @Test func theFolderIsLeftOutOfBackups() throws {
        _ = HostSession(store: host, sounds: TestSounds(), now: now, post: { _ in })
        let values = try directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }

    @Test func aRelaunchRepairsADamagedStatus() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: directory.appending(path: "status.json"))

        _ = HostSession(store: host, sounds: TestSounds(), now: now, post: { _ in })

        let status = try #require(try keyboard.readStatus())
        #expect(status.canRecord == false, "no session survives a restart")
        #expect(status.sessionExpiresAt == nil)
    }

    @Test func aDamagedFileIsAnError() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: directory.appending(path: "status.json"))
        #expect(throws: DecodingError.self) { try keyboard.readStatus() }
    }
}
