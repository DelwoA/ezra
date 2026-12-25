import Testing

@testable import EzraDictation

@Suite struct DraftReportTests {
    private func draft(
        _ audio: Int, _ took: Int, _ behind: Int?, isInFront: Bool = false, followsChunk: Bool = false
    ) -> DraftSummary.Draft {
        .init(
            audio: .milliseconds(audio), took: .milliseconds(took), isInFront: isInFront,
            behind: behind.map { .milliseconds($0) }, followsChunk: followsChunk)
    }

    private func entry(_ drafts: DraftSummary?, recorded: Int = 20_300) -> DraftReport.Entry {
        .init(
            modelID: "small.en", recorded: .milliseconds(recorded), drafts: drafts,
            textAfterTick: .milliseconds(1_400), heatBefore: .nominal, heatAfter: .fair,
            isLowPowerMode: false,
            memory: .init(used: 421_632_410, left: 0), highestMemory: 477_102_080)
    }

    private func report(_ entries: DraftReport.Entry...) -> DraftReport {
        var report = DraftReport(device: "iPhone13,4", system: "iOS 27.3", app: "0.1.0 (6)")
        for entry in entries { report.add(entry) }
        return report
    }

    /// Catches a line that is missing, a median of the wrong drafts, and a field that shows up without anyone deciding
    /// so. The text is all that we get back, and it decides whether live words are built.
    @Test func theReportHoldsOnlyTheseNumbers() {
        var summary = DraftSummary()
        summary.drafts = [
            draft(1_000, 9_000, 9_000, isInFront: true),
            draft(1_000, 300, 1_300), draft(2_000, 400, 1_400), draft(2_900, 500, 1_800),
            draft(3_000, 600, 1_900), draft(6_900, 1_000, 2_100),
            draft(7_000, 1_400, 3_300), draft(13_900, 1_500, 4_100),
            draft(14_000, 2_600, 6_200),
            draft(3_700, 800, 7_900, followsChunk: true),
            // A piece whose words were on screen already. It has no delay, and its time counts.
            draft(6_000, 800, nil),
        ]
        summary.failures = ["com.example.first 1", "com.example.last 2"]
        summary.longestStop = .milliseconds(94)
        summary.stopAtTick = .milliseconds(41)
        summary.end = .slowToStop
        var failed = entry(DraftSummary(), recorded: 1_000)
        failed.modelID = nil
        failed.textAfterTick = nil
        failed.isLowPowerMode = true
        failed.memory.used = nil
        failed.highestMemory = nil
        #expect(
            report(entry(summary, recorded: 42_000), entry(nil), failed).text == """
                Live words test
                iPhone13,4, iOS 27.3, app 0.1.0 (6)
                Times are medians. The number of drafts is in brackets.

                1. Drafts on, small.en. Recorded 42.0 s
                   Drafts: 11 (in the app 1, behind another app 10), failed 2, last with com.example.last 2
                   No more drafts with this model: one was slow to stop
                   Audio up to 3 s: one draft 0.4 s, words 1.4 s behind the voice (3)
                   3 to 7 s: one draft 0.8 s, words 2.0 s behind the voice (3)
                   7 to 14 s: one draft 1.4 s, words 3.7 s behind the voice (2)
                   14 s and more: one draft 2.6 s, words 6.2 s behind the voice (1)
                   Up to 14 s together: 1.9 s behind, longest 4.1 s
                   First draft after a finished chunk: one draft 0.8 s, words 7.9 s behind the voice (1)
                   In the app: one draft 9.0 s, words 9.0 s behind the voice (1)
                   Stopping a draft: longest 0.09 s, at the tick 0.04 s
                   Text after the tick: 1.4 s
                   Heat: nominal before, fair after. Low Power Mode: off
                   Memory: 402.1 MB used, highest since the app started 455.0 MB

                2. Drafts off, small.en. Recorded 20.3 s
                   Text after the tick: 1.4 s
                   Heat: nominal before, fair after. Low Power Mode: off
                   Memory: 402.1 MB used, highest since the app started 455.0 MB

                3. Drafts on, no model. Recorded 1.0 s
                   Drafts: 0 (in the app 0, behind another app 0), failed 0
                   Stopping a draft: longest not measured, at the tick not measured
                   Text after the tick: none
                   Heat: nominal before, fair after. Low Power Mode: on
                   Memory: unknown used, highest since the app started unknown
                """)
    }

    /// Catches the two numbers that say how close iOS is to ending the app, missing from the text that we get back.
    @Test func whatADictationCostStandsBelowIt() {
        var meter = CostMeter(DictationCost(app: "0.1.0 (6)", startedAt: .distantPast))
        meter.heard(recorded: .milliseconds(100), at: .milliseconds(100))
        for second in [0, 60] {
            meter.read(
                processor: .seconds(second / 3), memory: nil, highestMemory: nil, at: .seconds(second))
        }
        var entry = entry(nil)
        entry.cost = meter.cost
        #expect(
            report(entry).text.hasSuffix(
                """
                highest since the app started 455.0 MB
                   Processor: highest 33 % of one core over 60 s
                   Longest gap in the sound: 59.90 s
                """))
    }

    /// Catches a page without numbers for somebody who dictates only inside the app.
    @Test func withoutAnotherAppTheDraftsInTheAppCount() {
        var summary = DraftSummary()
        summary.drafts = [draft(1_000, 300, 1_300, isInFront: true)]
        let text = report(entry(summary)).text
        #expect(text.contains("Audio up to 3 s: one draft 0.3 s, words 1.3 s behind the voice (1)"))
        #expect(!text.contains("In the app:"))
    }

    /// Catches a list that grows without an end, and dictations that change their number when an old one goes.
    @Test func theLastTenAreKept() {
        var report = report()
        for second in 1...12 { report.add(entry(nil, recorded: second * 1_000)) }
        #expect(report.entries.count == 10)
        #expect(!report.text.contains("\n2. "))
        #expect(report.text.contains("\n3. Drafts off, small.en. Recorded 3.0 s"))
        #expect(report.text.contains("\n12. Drafts off, small.en. Recorded 12.0 s"))
    }
}
