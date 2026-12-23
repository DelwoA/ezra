import Foundation
import Testing

@testable import EzraIPC

@Suite struct KeyboardOptionsTests {
    private let world = TwoProcesses()

    @Test func theyReachTheKeyboard() {
        world.options = .init(
            hapticsEnabled: false, hapticStrength: .crisp, appearance: .light, showsKeyboardTest: true)
        world.launchHost()
        world.showKeyboard()
        #expect(!world.client.hapticsEnabled)
        #expect(world.client.hapticStrength == .crisp)
        #expect(world.client.showsKeyboardTest)
        #expect(world.client.appearance == .light)
    }

    @Test func aChangeInTheAppReachesAKeyboardOnScreen() {
        world.launchHost()
        world.showKeyboard()
        #expect(world.client.appearance == .dark)
        world.host?.publish(setup: .ready, options: .init(appearance: .light), now: world.now)
        world.refresh()
        #expect(world.client.appearance == .light)
        // The app is gone, but its last word still counts.
        world.killHost()
        world.restartKeyboard()
        #expect(world.client.appearance == .light)
    }

    /// They are optional additions to version 1.
    @Test func aStatusWithoutThemIsStillReadable() throws {
        world.launchHost()
        world.killHost()
        var status = try #require(try world.hostStore.readStatus())
        status.hapticStrength = nil
        status.appearance = nil
        status.showsKeyboardTest = nil
        try world.hostStore.writeStatus(status)
        world.showKeyboard()
        #expect(world.client.state != .needsSetup(nil), "the status was read")
        #expect(world.client.hapticStrength == .standard)
        #expect(world.client.appearance == nil)
        #expect(!world.client.showsKeyboardTest)
    }

    /// Catches a test that everyone sees, and one that stays after the switch is off again. The signal is lost
    /// here, so the keyboard finds out when it next comes on screen.
    @Test func theKeyboardTestIsThereOnlyWhileTheSwitchIsOn() {
        world.launchHost()
        world.showKeyboard()
        #expect(!world.client.showsKeyboardTest)
        #expect(!KeyboardShortcut.offered(canOpenApp: true, showsKeyboardTest: false).contains(.keyboardTest))
        world.host?.publish(setup: .ready, options: .init(showsKeyboardTest: true), now: world.now)
        world.killHost()
        world.restartKeyboard()
        #expect(world.client.showsKeyboardTest, "the app's last word counts after a crash")
        world.launchHost()
        world.showKeyboard()
        #expect(!world.client.showsKeyboardTest)
    }

    /// Catches a test that disappears together with the shortcuts into the app, or that brings them back while
    /// nothing may open the app.
    @Test func theKeyboardTestDoesNotDependOnTheHandoff() {
        #expect(KeyboardShortcut.offered(canOpenApp: false, showsKeyboardTest: false).isEmpty)
        #expect(KeyboardShortcut.offered(canOpenApp: false, showsKeyboardTest: true) == [.keyboardTest])
        #expect(
            KeyboardShortcut.offered(canOpenApp: true, showsKeyboardTest: true)
                == [.page(.customize), .page(.glossary), .keyboardTest])
    }

    /// The green dot promises that the app does not have to open.
    @Test func aSessionIsLiveOnlyWhileTheHostCanRecord() {
        world.launchHost()
        world.showKeyboard()
        #expect(
            !world.client.isSessionLive(now: world.now), "the app is on screen, but the microphone is off")
        world.setSession(expiresAt: world.now + 900)
        world.refresh()
        #expect(world.client.isSessionLive(now: world.now))
        #expect(!world.client.isSessionLive(now: world.now + 900))
        world.setSession(expiresAt: nil)
        world.refresh()
        #expect(!world.client.isSessionLive(now: world.now))
        world.setSession(expiresAt: world.now + 900)
        world.killHost()
        world.showKeyboard()
        #expect(!world.client.isSessionLive(now: world.now), "nobody answers")
    }
}
