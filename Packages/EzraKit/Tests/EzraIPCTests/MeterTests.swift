import Foundation
import Synchronization
import Testing

@testable import EzraIPC

@Suite struct MeterTests {
    private let world = TwoProcesses()

    @Test func theKeyboardSeesOnlyNewAudio() throws {
        world.launchHost()
        world.showKeyboard()
        #expect(world.client.level(after: .distantPast) == nil, "nothing was recorded yet")
        world.startRecording()
        world.host?.writeLevel(0.25, for: world.requestId!)
        let first = try #require(world.client.level(after: .distantPast))
        #expect(first.level == 0.25)
        #expect(world.client.level(after: first.writtenAt) == nil, "a dead microphone must not look alive")
        // The same loudness again is still new audio.
        world.host?.writeLevel(0.25, for: world.requestId!)
        #expect(world.client.level(after: first.writtenAt)?.level == 0.25)
    }

    @Test func anotherRequestCannotMoveTheMeter() {
        world.launchHost()
        world.showKeyboard()
        world.startRecording()
        world.host?.writeLevel(1, for: UUID())
        #expect(world.client.level(after: .distantPast) == nil)
    }

    @Test(arguments: [(Float.nan, Float(0)), (-1, 0), (7, 1)])
    func aTornOrWrongValueStaysInRange(written: Float, expected: Float) throws {
        world.launchHost()
        try world.hostStore.writeMeter(written)
        #expect(try world.keyboardStore.readMeter()?.level == expected)
    }

    @Test func aShortFileIsIgnored() throws {
        world.launchHost()
        try Data([1, 2]).write(to: world.directory.appending(path: "ipc/meter.bin"))
        #expect(try world.keyboardStore.readMeter() == nil)
    }
}

final class Counter: Sendable {
    private let count = Mutex(0)
    var value: Int { count.withLock { $0 } }
    func add() { count.withLock { $0 += 1 } }
}
