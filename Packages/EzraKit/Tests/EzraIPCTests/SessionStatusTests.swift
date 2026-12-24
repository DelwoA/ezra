import Foundation
import Testing

@testable import EzraIPC

/// What the keyboard sees of the app's session.
@Suite struct SessionStatusTests {
    private let world = TwoProcesses()

    /// The app is in the background, with a session or without.
    private func background(withSession hasSession: Bool) {
        world.launchHost()
        world.setSession(expiresAt: hasSession ? world.now.addingTimeInterval(900) : nil)
        world.showKeyboard()
    }

    @Test func aSessionRecordsWithoutOpeningTheApp() {
        background(withSession: true)
        #expect(world.client.state == .ready)
        for _ in 0..<3 {
            world.startRecording()
            world.finishRecording()
            world.refresh()
            world.wait(5)
        }
        #expect(world.document == ["Hello", "Hello", "Hello"])
        #expect(world.opened.isEmpty)
    }

    /// Without the field, the keyboard would show "Ready" for a microphone that is off.
    @Test func theEndOfASessionReachesAKeyboardOnScreen() {
        background(withSession: true)
        world.wait(1)
        world.setSession(expiresAt: nil)
        #expect(world.refresh() == .sessionOff)
        world.tapMic()
        #expect(world.opened.count == 1)
    }

    @Test func aLostSignalAtTheEndOnlyDelaysTheHandoff() {
        background(withSession: true)
        world.losesSignals = true
        world.setSession(expiresAt: nil)
        // The keyboard has not looked at the files again.
        world.tapMic()
        world.wait(0.45)
        world.refresh()
        #expect(world.opened.count == 1)
        #expect(world.commands.isEmpty)
    }

    @Test func anInterruptedRecordingFailsAndTheNextTapOpensTheApp() {
        background(withSession: true)
        world.startRecording()
        world.host?.fail(world.requestId!, error: .interrupted, now: world.now)
        world.setSession(expiresAt: nil)
        #expect(world.refresh() == .failed(.interrupted))
        world.wait(1)
        world.tapMic()
        #expect(world.opened.count == 1)
        #expect(world.document.isEmpty)
    }

    /// Stop in the Live Activity during the transcription: the microphone is off, the text still comes.
    @Test func theTextArrivesAfterTheSessionEnded() {
        background(withSession: true)
        world.startRecording()
        world.host?.startedTranscribing(world.requestId!, now: world.now)
        world.setSession(expiresAt: nil)
        #expect(world.refresh() == .transcribing)
        world.host?.complete(world.requestId!, text: "Hello", now: world.now)
        #expect(world.refresh() == .sessionOff)
        #expect(world.document == ["Hello"])
    }

    @Test func aTerminatedHostSaysSoAtOnce() {
        background(withSession: true)
        world.startRecording()
        let id = world.requestId!
        world.host?.terminate(now: world.now)
        // Work that ends while iOS closes the process has no effect.
        world.host?.complete(id, text: "Late", now: world.now)
        world.killHost()
        #expect(world.refresh() == .failed(.hostRestarted))
        #expect(world.document.isEmpty)
        #expect((try? world.keyboardStore.readStatus())??.sessionExpiresAt == nil)
    }

    @Test func aTerminatedIdleHostIsNotReady() {
        background(withSession: true)
        world.host?.terminate(now: world.now)
        world.killHost()
        #expect(world.refresh() == .sessionOff)
    }

    /// Catches a page that says "off and erased" although the keyboard cannot know.
    @Test func aStatusThatCannotBeWrittenIsReported() throws {
        world.launchHost()
        let host = try #require(world.host)
        #expect(host.publish(setup: .ready, options: world.options, now: world.now))
        let folder = world.directory.appending(path: "ipc").path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder) }
        #expect(!host.publish(setup: .ready, options: world.options, now: world.now))
    }

    /// `canRecord` is an optional addition to version 1, so a status without it is still readable.
    @Test func aStatusWithoutTheFieldMeansReady() throws {
        background(withSession: true)
        var status = try #require(try world.hostStore.readStatus())
        status.canRecord = nil
        try world.hostStore.writeStatus(status)
        #expect(world.refresh() == .ready)
    }
}
