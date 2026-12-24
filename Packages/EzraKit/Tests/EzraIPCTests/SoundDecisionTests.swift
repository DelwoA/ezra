import Foundation
import Testing

@testable import EzraIPC

/// What happens to a saved recording, for everything that can be found beside it. The rows of the table in section 5 of
/// ARCHITECTURE_AND_PLAN.md, from the first to the last.
struct SoundDecisionTests {
    private static let day: TimeInterval = 24 * 60 * 60
    private static let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let id = UUID()
    private var now: Date { Self.now }

    private func intent(_ desired: IntentRecord.Desired = .record, of other: UUID? = nil) -> Found<
        IntentRecord
    > {
        .record(
            IntentRecord(
                requestId: other ?? id, seq: 1, desired: desired, createdAt: now, expiresAt: now))
    }

    private func result(_ age: TimeInterval = 60, keepUntil: Date? = nil) -> ResultRecord {
        ResultRecord(requestId: id, text: "Hello", completedAt: now - age, keepUntil: keepUntil)
    }

    private func receipt(isDelivered: Bool) -> Found<ReceiptRecord> {
        .record(ReceiptRecord(requestId: id, claimedAt: now, deliveredAt: isDelivered ? now : nil))
    }

    /// A recording of three seconds from five minutes ago, and nothing else than the request.
    private func decide(
        age: TimeInterval = 300, seconds: TimeInterval = 3, wasTried: Bool = false, isRunning: Bool = false,
        isThrownAway: Bool = false, intent: Found<IntentRecord>? = nil,
        result: Found<ResultRecord> = .nothing, receipt: Found<ReceiptRecord> = .nothing
    ) -> SoundDecision {
        .decide(
            SavedSound(
                requestId: id, changedAt: now - age, duration: seconds, wasTried: wasTried),
            isRunning: isRunning, isThrownAway: isThrownAway, intent: intent ?? self.intent(), result: result,
            receipt: receipt, now: now)
    }

    @Test func whatNobodyHasTouchedIsTranscribed() {
        #expect(decide() == .recover(byItself: true))
        #expect(decide(intent: intent(.finish)) == .recover(byItself: true))
    }

    // Bug: the app takes the file away from the dictation that is still writing it, or X on it takes the file before the
    // last piece, which then comes back as a file without an owner.
    @Test func aRunKeepsItsRecording() {
        #expect(decide(isRunning: true) == .leave)
        #expect(decide(isRunning: true, intent: intent(.cancel)) == .leave)
        #expect(decide(age: 2 * Self.day, isRunning: true) == .leave)
    }

    // Bug: the iPhone restarts, iOS starts the app before the first unlock, and it takes a closed file for a missing one.
    // The recording is then deleted, or its text comes a second time.
    @Test func aFileThatCannotBeReadDecidesNothing() {
        #expect(decide(intent: .unreadable) == .leave)
        #expect(decide(age: 2 * Self.day, intent: .unreadable) == .leave)
        #expect(decide(result: .unreadable) == .leave)
        #expect(decide(receipt: .unreadable) == .leave)
        #expect(decide(result: .record(result()), receipt: .unreadable) == .leave)
        #expect(decide(intent: intent(.cancel), result: .unreadable) == .leave)
    }

    // Bug: a recording that was thrown away becomes a text again.
    @Test func whatNobodyWantsGoesWithItsText() {
        let gone = SoundDecision.delete(.unwanted, withResult: true)
        #expect(decide(intent: intent(.cancel)) == gone)
        #expect(
            decide(intent: intent(of: UUID())) == gone, "it belongs only to the request that the intent names"
        )
        #expect(decide(isThrownAway: true) == gone)
        #expect(decide(isThrownAway: true, intent: .nothing) == gone)
        #expect(decide(isThrownAway: true, result: .record(result())) == gone)
    }

    // Bug: a text that is in the field already is written once more, or one that may be there is taken from the user.
    @Test func aReceiptEndsIt() {
        #expect(
            decide(result: .record(result()), receipt: receipt(isDelivered: true))
                == .delete(.delivered, withResult: true))
        #expect(
            decide(result: .record(result()), receipt: receipt(isDelivered: false))
                == .delete(.delivered, withResult: false))
        #expect(decide(receipt: receipt(isDelivered: true)) == .delete(.delivered, withResult: true))
    }

    // Bug: the text exists and is written again, or it lasts a day from now and not from the last word.
    @Test func aTextIsNeverWrittenTwice() throws {
        let end = now - 300 + Self.day
        #expect(decide(result: .record(result())) == .keepText(result(keepUntil: end)))
        #expect(decide(wasTried: true, result: .record(result())) == .keepText(result(keepUntil: end)))
        // A text that has less time keeps that.
        let earlier = now + 60
        #expect(
            decide(result: .record(result(keepUntil: earlier))) == .keepText(result(keepUntil: earlier)))
        #expect(
            decide(age: Self.day, result: .record(result())) == .delete(.old, withResult: false),
            "it has its own end")
    }

    // Bug: a private recording stays on the iPhone for ever, or goes a moment too early.
    @Test func aDayIsTheEnd() {
        #expect(decide(age: Self.day - 1) == .recover(byItself: true))
        #expect(decide(age: Self.day) == .delete(.old, withResult: true))
        #expect(decide(age: 30 * Self.day, wasTried: true) == .delete(.old, withResult: true))
        #expect(decide(age: Self.day, intent: .nothing) == .delete(.old, withResult: true))
    }

    // Bug: a clock that was set back makes a new recording a day old, or gives an old one more than a day.
    @Test func theFutureCountsAsNow() {
        #expect(decide(age: -3 * Self.day) == .recover(byItself: true))
        #expect(
            decide(age: -3 * Self.day, result: .record(result()))
                == .keepText(result(keepUntil: now + Self.day)))
    }

    // Bug: the app died before the first word, and the user is sent for a text that cannot exist.
    @Test func aRecordingWithoutSoundIsNoRecording() {
        #expect(decide(seconds: 0) == .delete(.empty, withResult: true))
    }

    // Bug: a recording that ends the app ends it at every start.
    @Test func whatMayHaveEndedTheAppWaitsForTheUser() {
        #expect(decide(wasTried: true) == .recover(byItself: false))
    }

    // Bug: without a request, a text is written that no keyboard will ever ask for, or the recording is lost at once.
    @Test func withoutARequestItWaits() {
        #expect(decide(intent: .nothing) == .leave)
    }

    /// Bug: a damaged file is taken for one that iOS keeps closed, so that the recording is never settled.
    @Test func damagedIsNotUnreadable() {
        struct Closed: Error {}
        let damaged = DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: ""))
        #expect(Found<ResultRecord> { throw damaged } == .nothing)
        #expect(Found<ResultRecord> { throw Closed() } == .unreadable)
        #expect(Found<ResultRecord> { nil } == .nothing)
        #expect(Found { result() } == .record(result()))
    }
}
