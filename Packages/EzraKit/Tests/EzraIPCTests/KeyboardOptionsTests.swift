import Foundation
import Testing

@testable import EzraIPC

@Suite struct KeyboardOptionsTests {
    private let world = TwoProcesses()

    @Test func theyReachTheKeyboard() {
        world.options = .init(hapticsEnabled: false, hapticStrength: .crisp, appearance: .light)
        world.launchHost()
        world.showKeyboard()
        #expect(!world.client.hapticsEnabled)
        #expect(world.client.hapticStrength == .crisp)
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
        try world.hostStore.writeStatus(status)
        world.showKeyboard()
        #expect(world.client.state != .needsSetup(nil), "the status was read")
        #expect(world.client.hapticStrength == .standard)
        #expect(world.client.appearance == nil)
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
