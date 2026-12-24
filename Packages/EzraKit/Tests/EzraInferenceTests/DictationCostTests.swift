import Foundation
import Testing

@testable import EzraInference

@Suite struct DictationCostTests {
    private var meter = CostMeter(
        DictationCost(app: "0.1.0 (6)", startedAt: Date(timeIntervalSince1970: 1_800_000_000)))

    private mutating func read(processor: Double, at second: Int) {
        meter.read(
            processor: .seconds(processor), memory: 100 << 20, highestMemory: 120 << 20, at: .seconds(second))
    }

    /// Catches a share of the whole dictation, or of the last second. iOS counts over the last 60 seconds, so a busy
    /// minute has to show although five quiet ones follow.
    @Test mutating func theHighestMinuteCounts() {
        // The process had worked before, and that does not count.
        var processor = 500.0
        for second in 0...300 {
            read(processor: processor, at: second)
            processor += (100..<160).contains(second) ? 0.75 : 0.25
        }
        #expect(meter.cost.load == .init(processor: .seconds(45), window: .seconds(60)))
    }

    /// Catches ten busy seconds at the start, as when the model is loaded, that count as the highest minute.
    @Test mutating func aShortTimeGivesWayToAWholeMinute() {
        read(processor: 0, at: 0)
        read(processor: 10, at: 10)
        #expect(meter.cost.load == .init(processor: .seconds(10), window: .seconds(10)))
        read(processor: 15, at: 60)
        #expect(meter.cost.load == .init(processor: .seconds(15), window: .seconds(60)))
    }

    /// Catches a microphone that died and never shows up, because no piece came to end the gap.
    @Test mutating func aGapCountsWhileItLasts() {
        meter.heard(recorded: .milliseconds(400), at: .seconds(1))
        meter.heard(recorded: .milliseconds(500), at: .milliseconds(1_100))
        #expect(meter.cost.longestGap == .milliseconds(100))
        read(processor: 0, at: 5)
        #expect(meter.cost.longestGap == .milliseconds(3_900))
        #expect(meter.cost.recorded == .milliseconds(500))
    }

    /// Catches a wait for the text that counts as a gap in the sound.
    @Test mutating func theTimeAfterTheRecordingIsNoGap() {
        meter.heard(recorded: .milliseconds(400), at: .seconds(1))
        meter.recordingEnded(at: .milliseconds(1_200))
        read(processor: 0, at: 9)
        #expect(meter.cost.longestGap == .milliseconds(200))
    }

    @Test mutating func theTextHoldsOnlyTheseNumbers() {
        #expect(
            meter.cost.text == """
                App 0.1.0 (6)
                Started: 2027-01-15T08:00:00Z
                Recorded 0.0 s. The app ended while it recorded
                Processor: highest not measured
                Longest gap in the sound: not measured
                Memory: unknown used, highest since the app started unknown
                """)
        read(processor: 1, at: 0)
        meter.heard(recorded: .milliseconds(46_100), at: .seconds(46))
        meter.recordingEnded(at: .milliseconds(46_120))
        read(processor: 24, at: 46)
        #expect(
            meter.cost.text == """
                App 0.1.0 (6)
                Started: 2027-01-15T08:00:00Z
                Recorded 46.1 s. The app ended while it made the text
                Processor: highest 50 % of one core over 46 s
                Longest gap in the sound: 0.12 s
                Memory: 100.0 MB used, highest since the app started 120.0 MB
                """)
        meter.end()
        #expect(meter.cost.text.contains("Recorded 46.1 s. It was over before the app ended"))
    }

    /// Catches numbers that are written only at the end. iOS ends the app without a word, so what is in the file a
    /// moment after the start is all there will ever be.
    @Test(.timeLimit(.minutes(1))) func theFileIsThereBeforeTheEnd() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "cost-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "new/last.json")
        #expect(DictationCost(contentsOf: file) == nil)

        let recorder = DictationCostRecorder(app: "0.1.0 (6)", file: file)
        recorder.heard(recorded: .seconds(3))
        while DictationCost(contentsOf: file)?.recorded != .seconds(3) {
            try await Task.sleep(for: .milliseconds(20))
        }
        let running = try #require(DictationCost(contentsOf: file))
        #expect(running.step == .recording)
        #expect(try #require(running.memory) > 1 << 20)

        recorder.recordingEnded()
        let last = recorder.finish()
        #expect(last.step == .over)
        #expect(DictationCost(contentsOf: file) == last)
        #expect(try #require(last.load).processor > .zero, "this process has worked since the start")

        try Data("{".utf8).write(to: file)
        #expect(DictationCost(contentsOf: file) == nil)
    }
}
