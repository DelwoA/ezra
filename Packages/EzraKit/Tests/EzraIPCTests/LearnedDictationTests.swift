import Foundation
import Testing

@testable import EzraIPC

/// Which dictations the app may learn from. `NoDuplicateTests` does the same in random order.
@Suite struct LearnedDictationTests {
    private let world = TwoProcesses()

    init() {
        world.launchHost()
        world.showKeyboard()
    }

    private func dictate(_ text: String) {
        world.startRecording()
        world.finishRecording(text: text)
        world.refresh()
    }

    /// Catches one that is never counted, one that is counted before the keyboard has it, and one that counts twice because
    /// the signal came twice. `TwoProcesses` checks that the text is deleted by then.
    @Test func aDeliveredTextCountsOnce() {
        world.startRecording()
        world.finishRecording(text: "one")
        world.runHost()
        #expect(world.learned.isEmpty, "nobody has it yet")
        world.refresh()
        world.runHost()
        #expect(world.learned == ["one"])
        world.readIntent()
        world.openApp()
        #expect(world.learned == ["one"])
    }

    /// Catches a password that was dictated.
    @Test func aPrivateFieldTeachesNothing() {
        world.isPrivateField = true
        dictate("one")
        world.runHost()
        #expect(world.document == ["one"])
        #expect(!world.isOnDisk("one"))
        #expect(world.learned.isEmpty)
    }

    /// The app in front can send the text at once and show a field for a password. The other way round is worse. Catches a
    /// question that is asked after the text went in.
    @Test func theFieldThatGetsTheTextCounts() {
        world.isPrivateField = true
        world.whileTyping = { [world] in world.isPrivateField = false }
        dictate("one")
        world.runHost()
        #expect(world.learned.isEmpty)
    }

    /// The way over the chip has its own call.
    @Test(arguments: [true, false]) func anOfferedTextCountsToo(isPrivate: Bool) {
        world.startRecording()
        world.finishRecording(text: "one")
        world.field = UUID()
        world.refresh()
        world.isPrivateField = isPrivate
        #expect(world.tapChip())
        world.runHost()
        #expect(world.learned == (isPrivate ? [] : ["one"]))
    }

    /// Catches words of a text that nobody wanted, or that nobody has seen.
    @Test func whatWasNotInsertedIsNotLearned() {
        world.startRecording()
        world.client.cancel(now: world.now)
        world.runHost()
        world.finishRecording(text: "thrown away")
        world.runHost()

        world.startRecording()
        world.finishRecording(text: "expired")
        world.field = UUID()
        world.refresh()
        world.wait(700)
        world.openApp()
        #expect(!world.isOnDisk("expired"))
        #expect(world.learned.isEmpty)
    }

    /// The keyboard has inserted it, and died before it could say so. Then nobody knows.
    @Test func aTextThatMayBeInsertedIsNotLearned() {
        world.startRecording()
        world.finishRecording(text: "one")
        world.refresh(crashingAt: .afterInserting)
        world.runHost()
        world.wait(700)
        world.openApp()
        #expect(world.document == ["one"])
        #expect(world.learned.isEmpty)
    }

    /// The app dies before it hears of the delivery, and starts twice.
    @Test func theNextStartOfTheAppCatchesUpOnce() {
        dictate("one")
        world.killHost()
        world.launchHost()
        #expect(world.learned == ["one"])
        world.killHost()
        world.launchHost()
        #expect(world.learned == ["one"])
    }

    /// Catches a dictation that counts twice, because it is still there after it was counted: a crash between the two
    /// leaves the same picture.
    @Test func aTextThatCannotBeDeletedIsNotLearnedYet() throws {
        dictate("one")
        let results = world.directory.appending(path: "ipc/results").path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: results)
        world.runHost()
        world.openApp()
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: results)
        #expect(world.learned.isEmpty)
        world.openApp()
        world.openApp()
        #expect(world.learned == ["one"])
    }

    /// A recording that outlives the app goes another way through `HostSession`.
    @Test func aSavedRecordingTeachesOnceToo() {
        world.savesSound = true
        world.sounds.refusesToDelete = true
        dictate("one")
        world.runHost()
        #expect(world.learned.isEmpty, "the text waits for its recording")
        world.sounds.refusesToDelete = false
        world.openApp()
        world.openApp()
        #expect(world.learned == ["one"])
    }

    /// An old keyboard still runs after an update, and does not know the question. Catches nil that counts as yes.
    @Test func aReceiptWithoutTheAnswerTeachesNothing() throws {
        dictate("one")
        let id = try #require(world.requestId)
        let receipt = world.directory.appending(path: "ipc/receipts/\(id.uuidString).json")
        let text = try String(contentsOf: receipt, encoding: .utf8)
        let old = text.replacing(#","mayLearn":true"#, with: "").replacing(#""mayLearn":true,"#, with: "")
        #expect(text != old)
        try Data(old.utf8).write(to: receipt)
        world.runHost()
        #expect(!world.isOnDisk("one"))
        #expect(world.learned.isEmpty)
    }
}
