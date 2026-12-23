import Foundation
import Testing

@testable import EzraIPC

/// The finger lifts from the microphone button.
@Suite struct HoldToTalkTests {
    private let world = TwoProcesses()

    init() {
        world.launchHost()
        world.showKeyboard()
    }

    @Test func liftingStopsTheRecording() throws {
        world.startRecording()
        #expect(world.client.finish(now: world.now))
        #expect(world.client.state == .transcribing)
        world.runHost()
        #expect(world.commands.last == .finish(requestId: try #require(world.requestId)))
    }

    /// A tap would cancel here. A finger that lifts wants its text.
    @Test func liftingBeforeTheFirstAudioStillStops() throws {
        world.tapMic()
        world.runHost()
        world.refresh()
        #expect(world.client.state == .preparing)
        #expect(world.client.finish(now: world.now))
        world.runHost()
        let id = try #require(world.requestId)
        #expect(world.commands == [.start(requestId: id), .finish(requestId: id)])
        world.finishRecording()
        world.refresh()
        #expect(world.document == ["Hello"])
    }

    @Test func liftingAfterItEndedDoesNothing() {
        world.startRecording()
        world.finishRecording()
        world.refresh()
        #expect(!world.client.finish(now: world.now))
        #expect(world.document == ["Hello"])
    }
}
